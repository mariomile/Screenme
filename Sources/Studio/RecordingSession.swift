//
//  RecordingSession.swift
//
//  A recording is a folder: the screen movie, the camera movie when there is
//  one, the input sidecar, the capture manifest, and `edit.json`, where the
//  editor keeps its edits.
//

import CoreGraphics
import Foundation

nonisolated struct RecordingSession: Sendable, Equatable {
    /// The person mattes a cutout draws through, made once from the camera
    /// in the background; derived data, rebuilt whenever it's missing.
    static let cameraMatteFileName = "camera-matte-v1.mov"
    static let editDocumentFileName = "edit.json"
    /// Base name for an imported soundtrack. The picked file is copied in
    /// beside the footage (keeping its own extension) so the recording keeps
    /// playing after the original is moved or deleted.
    static let replacementAudioBaseName = "audio-replacement"

    let directoryURL: URL

    var screenURL: URL { directoryURL.appendingPathComponent(RecordingFiles.screen) }
    var cameraURL: URL { directoryURL.appendingPathComponent(RecordingFiles.camera) }
    var pointerCaptureURL: URL { directoryURL.appendingPathComponent(RecordingFiles.input) }
    var captureManifestURL: URL { directoryURL.appendingPathComponent(RecordingFiles.manifest) }
    var editDocumentURL: URL { directoryURL.appendingPathComponent(Self.editDocumentFileName) }

    var hasCamera: Bool {
        FileManager.default.fileExists(atPath: cameraURL.path)
    }

    func loadCaptureManifest() -> CaptureManifest? {
        guard let data = try? Data(contentsOf: captureManifestURL) else { return nil }
        return try? CaptureManifest.decoder.decode(CaptureManifest.self, from: data)
    }

    func loadPointerCapture() -> PointerCaptureFile? {
        guard let data = try? Data(contentsOf: pointerCaptureURL) else { return nil }
        return try? CaptureManifest.decoder.decode(PointerCaptureFile.self, from: data)
    }

    /// Nil for a recording never edited. Throws when there are edits this version cannot read.
    func loadEditDocument() throws -> RecordingEditDocument? {
        guard FileManager.default.fileExists(atPath: editDocumentURL.path) else { return nil }
        return try CaptureManifest.decoder.decode(RecordingEditDocument.self, from: Data(contentsOf: editDocumentURL))
    }

    private static let unreadablePrefix = "edit.unreadable-"

    /// Moves edits that cannot be read out of the way of the next save. The media they use stays with them.
    func setAsideEditDocument() throws {
        let name = Self.unreadablePrefix + "\(Int(Date().timeIntervalSince1970)).json"
        try FileManager.default.moveItem(at: editDocumentURL, to: directoryURL.appendingPathComponent(name))
    }

    var hasUnreadableEdits: Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: directoryURL.path)) ?? []).contains { $0.hasPrefix(Self.unreadablePrefix) }
    }

    func writeEditDocument(_ document: RecordingEditDocument) throws {
        let data = try CaptureManifest.encoder.encode(document)
        try data.write(to: editDocumentURL, options: .atomic)
    }
}
