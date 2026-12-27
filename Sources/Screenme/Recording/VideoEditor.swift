import AppKit
import Studio
import SwiftUI

/// The video editor's window. The editor itself is the `Studio` module; what it needs of the app goes through `StudioHost`.
@MainActor
enum VideoEditor {
    /// Recordings whose folder is being prepared: opening one twice at once would prepare it twice.
    private static var opening: Set<UUID> = []

    static func open(_ item: CaptureItem) {
        let title = item.fileName
        let id = "videoEditor-\(item.id.uuidString)"
        if WindowPresenter.shared.focus(id) { return }
        guard opening.insert(item.id).inserted else { return }
        Task {
            defer { opening.remove(item.id) }
            do {
                let folder = try await RecordingFolder.forEditing(item.url, events: RecordingEvents.events(for: item.url)).url
                connect()
                let window = WindowPresenter.shared.show(id, title: title, size: CGSize(width: 1280, height: 860),
                                                         style: [.titled, .closable, .miniaturizable, .resizable],
                                                         sizingOptions: .minSize, bridging: [.toolbars, .title]) {
                    StudioHost.editor(folder: folder, title: title)
                }
                window.toolbarStyle = .unified
            } catch {
                CaptureCoordinator.shared.report(error)
            }
        }
    }

    /// Set again for every window: whether there is a bucket to upload to can change in Settings.
    private static func connect() {
        StudioHost.exportDirectory = { Storage.saveDirectory }
        StudioHost.spokenLanguage = { Transcription.spokenLanguage }
        StudioHost.deliver = { file, folder in try deliver(file, from: folder) }
        StudioHost.makeGIF = { video, fps, maxWidth, progress in
            let gif = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gif")
            try await GIFExporter.export(video, to: gif, fps: fps, maxWidth: maxWidth, progress: progress)
            return gif
        }
        StudioHost.makeReport = { folder in
            guard let item = recording(in: folder) else { return }
            await CaptureAction.reportForAI.perform(item)
        }
        StudioHost.upload = nil
        if (try? UploadSettings.load()) != nil {
            StudioHost.upload = { file, _, progress in try await S3Upload.share(file, settings: UploadSettings.load(), progress: progress).link }
        }
    }

    /// A finished video or GIF is a new capture: it goes to the Library, shows its card and is copied when Copy file to
    /// clipboard is on. Never the other after-recording actions: Open in video editor would open an editor on the export.
    private static func deliver(_ file: URL, from folder: URL) throws -> URL {
        let url = Storage.newURL(extension: file.pathExtension)
        try FileManager.default.moveItem(at: file, to: url)
        var item = CaptureItem(url: url, kind: file.pathExtension == "gif" ? .gif : .video)
        item.source = recording(in: folder)?.source
        CaptureCoordinator.shared.record(item)
        QuickAccess.shared.show(item, preview: nil, file: Task { url })
        if Prefs[Pref.afterRecordingCopy] { Clipboard.copy(item) }
        return url
    }

    private static func recording(in folder: URL) -> CaptureItem? {
        CaptureHistory.shared.items.first { Sidecar.tracks.url(for: $0.url).path == folder.path }
    }
}
