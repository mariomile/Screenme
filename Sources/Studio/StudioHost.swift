//
//  StudioHost.swift
//  Studio
//
//  Everything the editor asks of the app it lives in. The app fills these in
//  once at launch; nothing else in this module reaches outside it.
//

import AppKit
import Metal
import SwiftUI

@MainActor
public enum StudioHost {
    /// Where exports are saved.
    public static var exportDirectory: () -> URL = {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }
    /// Uploads a finished video and returns its link. Nil hides Share.
    public static var upload: ((_ file: URL, _ title: String?, _ progress: @escaping @Sendable (Double) -> Void) async throws -> String)?

    nonisolated static var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Screenme", isDirectory: true)
    }

    nonisolated static var bundle: Bundle { Bundle(for: BundleToken.self) }
}

nonisolated private final class BundleToken {}

extension MTLDevice {
    /// The shaders are compiled into this module, not into the app.
    nonisolated func makeStudioLibrary() -> MTLLibrary? {
        try? makeDefaultLibrary(bundle: StudioHost.bundle)
    }
}

/// The app a recording was made of, kept in its manifest.
nonisolated struct CaptureSource: Codable, Sendable, Hashable {
    var bundleIdentifier: String?
    var appName: String
    var windowTitle: String?
}

/// Uploads in flight, for the progress on the Share button.
@MainActor
@Observable
final class StudioUploads {
    static let shared = StudioUploads()

    private(set) var progress: [UUID: Double] = [:]
    @ObservationIgnored private var tasks: [UUID: Task<String, Error>] = [:]

    var isAvailable: Bool { StudioHost.upload != nil }

    func upload(itemID: UUID, fileURL: URL, title: String) async throws -> String {
        guard let upload = StudioHost.upload else { throw CocoaError(.featureUnsupported) }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        progress[itemID] = 0
        let task = Task {
            try await upload(fileURL, trimmed.isEmpty ? nil : trimmed) { fraction in
                Task { @MainActor in
                    guard StudioUploads.shared.progress[itemID] != nil else { return }
                    StudioUploads.shared.progress[itemID] = fraction
                }
            }
        }
        tasks[itemID] = task
        defer {
            progress[itemID] = nil
            tasks[itemID] = nil
        }
        return try await task.value
    }

    func cancelUpload(for itemID: UUID) {
        tasks[itemID]?.cancel()
    }
}

struct StudioSharePopover: View {
    let onConfirm: (String) -> Void
    @State private var title: String
    @Environment(\.dismiss) private var dismiss

    init(suggestedTitle: String, onConfirm: @escaping (String) -> Void) {
        self.onConfirm = onConfirm
        _title = State(initialValue: suggestedTitle)
    }

    var body: some View {
        InspectorPopover(
            title: "Share",
            message: "Uploads to your bucket and copies the link.",
            confirmTitle: "Upload",
            onCancel: { dismiss() },
            onConfirm: {
                dismiss()
                onConfirm(title)
            }
        ) {
            VStack(alignment: .leading, spacing: InspectorMetrics.groupLabelSpacing) {
                InspectorGroupLabel("Title")
                TextField("Title", text: $title, prompt: Text("Untitled"))
                    .labelsHidden()
                    .lineLimit(1)
                    .inspectorTextField()
            }
        }
    }
}

/// The export's progress as a bar on the Dock icon.
enum StudioDockProgress {
    static func show(_ fraction: Double) {
        let tile = NSApp.dockTile
        tile.contentView = NSHostingView(rootView: DockIcon(fraction: fraction))
        tile.display()
    }

    private struct DockIcon: View {
        let fraction: Double

        var body: some View {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .overlay(alignment: .bottom) {
                    ProgressView(value: fraction)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 14)
                }
        }
    }
}

enum StudioPreferences {
    static let studioCardInspectorKey = "studioCardInspector"
    static let studioAutoTranscribeKey = "studioAutoTranscribe"
    static let transcriptionVocabularyKey = "transcriptionVocabulary"
    static let revealExportInFinder = true

    static var exportDirectory: URL { StudioHost.exportDirectory() }

    static var studioAutoTranscribe: Bool {
        UserDefaults.standard.object(forKey: studioAutoTranscribeKey) as? Bool ?? true
    }

    /// Words the transcriber should expect: product names and jargon it
    /// would otherwise mishear. One per line.
    static var transcriptionVocabulary: [String] {
        get {
            (UserDefaults.standard.string(forKey: transcriptionVocabularyKey) ?? "")
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        set {
            UserDefaults.standard.set(newValue.joined(separator: "\n"), forKey: transcriptionVocabularyKey)
        }
    }

    /// Adds words to the vocabulary, skipping ones already there in any case.
    static func addTranscriptionVocabulary(_ words: [String]) {
        var vocabulary = transcriptionVocabulary
        var known = Set(vocabulary.map { $0.lowercased() })
        for word in words {
            let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, known.insert(trimmed.lowercased()).inserted else { continue }
            vocabulary.append(trimmed)
        }
        transcriptionVocabulary = vocabulary
    }
}
