//
//  StudioHost.swift
//
//  Everything the editor asks of the app it lives in. The app fills these in
//  once; nothing else in this module reaches outside it.
//
//  This module is ported from Screendrop (CC0); see LICENSE-Screendrop.txt.
//

import AppKit
import Metal
import SwiftUI

@MainActor
public enum StudioHost {
    /// The editor for one recording folder. A plain view: a type of this module in the app's code would load the
    /// module when the app starts, and it must load only when an editor opens.
    public static func editor(folder: URL, title: String) -> AnyView {
        AnyView(RecordingStudioWindow(folder: folder, title: title))
    }

    /// Takes a finished video or GIF from a temporary place into the app's Library and returns where it is now.
    public static var deliver: (_ file: URL, _ folder: URL) async throws -> URL = { file, _ in file }
    /// Turns a finished video into a GIF at a new temporary place. `maxWidth` 0 keeps the width.
    public static var makeGIF: (_ video: URL, _ fps: Int, _ maxWidth: Int, _ progress: @escaping @Sendable (Double) -> Void) async throws -> URL = { _, _, _, _ in
        throw CocoaError(.featureUnsupported)
    }
    /// Makes the Report for AI of the recording whose folder this is.
    public static var makeReport: (_ folder: URL) async -> Void = { _ in }
    /// Uploads a finished video and returns its link. Nil hides Share.
    public static var upload: ((_ file: URL, _ title: String?, _ progress: @escaping @Sendable (Double) -> Void) async throws -> String)?
    /// The language spoken in recordings.
    public static var spokenLanguage: () -> Locale = { .current }
    /// Where an audio-only export is saved.
    public static var exportDirectory: () -> URL = {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    /// Where the editor remembers its choices. Tests use their own.
    nonisolated(unsafe) static var defaults = UserDefaults.standard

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

/// Mirrors every in-flight export onto the single shared Dock icon. Several
/// can run at once, so progress is averaged rather than one export's updates
/// fighting another's.
@MainActor
final class DockExportProgressCoordinator {
    static let shared = DockExportProgressCoordinator()

    private var progressByTask: [UUID: Double] = [:]

    private init() {}

    func start() -> UUID {
        let id = UUID()
        progressByTask[id] = 0
        updateDockIcon()
        return id
    }

    func update(_ id: UUID, progress: Double) {
        guard progressByTask[id] != nil else { return }
        progressByTask[id] = min(max(progress, 0), 1)
        updateDockIcon()
    }

    func finish(_ id: UUID) {
        guard progressByTask.removeValue(forKey: id) != nil else { return }
        updateDockIcon()
    }

    private func updateDockIcon() {
        guard !progressByTask.isEmpty else {
            NSApp.dockTile.contentView = nil
            NSApp.dockTile.display()
            return
        }
        let average = progressByTask.values.reduce(0, +) / Double(progressByTask.count)
        StudioDockProgress.show(average)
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
    static let studioAutoTranscribeKey = "studioAutoTranscribe"
    static let transcriptionVocabularyKey = "transcriptionVocabulary"
    static var studioAutoTranscribe: Bool {
        StudioHost.defaults.object(forKey: studioAutoTranscribeKey) as? Bool ?? true
    }

    /// Words the transcriber should expect: product names and jargon it
    /// would otherwise mishear. One per line.
    static var transcriptionVocabulary: [String] {
        get {
            (StudioHost.defaults.string(forKey: transcriptionVocabularyKey) ?? "")
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        set {
            StudioHost.defaults.set(newValue.joined(separator: "\n"), forKey: transcriptionVocabularyKey)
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
