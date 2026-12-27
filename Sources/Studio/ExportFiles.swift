//
//  ExportFiles.swift
//
//  What the exporter needs to know about each format, and where an
//  audio-only export is saved.
//

import AVFoundation

extension VideoExportContainer {
    var fileExtension: String { rawValue.lowercased() }

    /// What the writer makes. A GIF is made from an MP4 render.
    var fileType: AVFileType {
        switch self {
        case .mov: .mov
        case .mp4, .gif: .mp4
        }
    }

    /// Faststart puts the index ahead of the media so a shared link plays
    /// before it finishes downloading. It costs the writer an extra pass,
    /// so only the format people stream asks for it.
    var supportsFastStart: Bool { self == .mp4 }
}

enum ExportFiles {
    /// Moves an audio export from its temporary place into the export
    /// folder, under a name that is not taken.
    @MainActor
    static func saveAudio(_ file: URL, named fileName: String) throws -> URL {
        let directory = StudioHost.exportDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = uniqueURL(for: fileName, in: directory)
        try FileManager.default.moveItem(at: file, to: destination)
        return destination
    }

    private static func uniqueURL(for fileName: String, in directory: URL) -> URL {
        let original = directory.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: original.path) else { return original }

        let base = original.deletingPathExtension().lastPathComponent
        for index in 1...10_000 {
            let candidate = directory
                .appendingPathComponent("\(base) \(index)")
                .appendingPathExtension(original.pathExtension)
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return directory
            .appendingPathComponent("\(base) \(UUID().uuidString)")
            .appendingPathExtension(original.pathExtension)
    }
}
