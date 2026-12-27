import AppKit
import ScreenCaptureKit
import UniformTypeIdentifiers

enum Capturer {
    /// A still image of `target`, honoring the screenshot preferences (cursor, shadow, retina).
    static func screenshot(_ target: CaptureTarget) async throws -> CGImage {
        let (filter, config) = try await target.streamSetup(showsCursor: Prefs[Pref.showCursorInShots],
                                                            retina: Prefs[Pref.retinaResolution])
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// What `target` shows now at one pixel per point, with `overlay`, one of Screenme's windows, in the picture.
    static func still(of target: CaptureTarget, including overlay: NSWindow) async throws -> CGImage {
        let (filter, config) = try await target.streamSetup(retina: false, including: [CGWindowID(overlay.windowNumber)])
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}

enum Storage {
    /// Captures live in Application Support (not Caches, which macOS may purge) so history keeps working. The same
    /// folder the `screenme` tool reads (`ScreenmePaths.captures`).
    static let directory: URL = {
        let url = ScreenmePaths.captures
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static var saveDirectory: URL { URL(fileURLWithPath: Prefs[Pref.saveDirectory]) }

    static func newURL(extension ext: String) -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let prefix = Prefs[Pref.fileNamePrefix].isEmpty ? "Screenme" : Prefs[Pref.fileNamePrefix]
        var url = directory.appendingPathComponent("\(prefix) \(formatter.string(from: Date())).\(ext)")
        var n = 2
        // A recording has its name as soon as it starts, and its file when it stops.
        while [url, Sidecar.tracks.url(for: url)].contains(where: { FileManager.default.fileExists(atPath: $0.path) }) {
            url = directory.appendingPathComponent("\(prefix) \(formatter.string(from: Date())) \(n).\(ext)")
            n += 1
        }
        return url
    }

    /// Writes in the user's chosen format (PNG or JPEG).
    static func write(_ image: CGImage, scale: CGFloat) throws -> URL {
        let url = newURL(extension: Prefs[Pref.imageFormat].fileExtension)
        try write(image, to: url, scale: scale)
        return url
    }

    /// Encodes `image` into `url` in the format its extension names. Safe off the main thread.
    static func write(_ image: CGImage, to url: URL, scale: CGFloat) throws {
        guard let data = encoded(image, as: ImageFormat(of: url), scale: scale) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url)
    }

    /// `image` as a file of `format`, JPEG at the user's quality. Safe off the main thread.
    /// `scale` is its pixels per point, saved as its DPI (144 for Retina): without it apps show a Retina capture
    /// at twice its size on screen, blurred.
    static func encoded(_ image: CGImage, as format: ImageFormat, scale: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, format.type.identifier as CFString, 1, nil) else { return nil }
        var properties: [CFString: Any] = [kCGImagePropertyDPIWidth: 72 * scale, kCGImagePropertyDPIHeight: 72 * scale]
        if format == .jpg { properties[kCGImageDestinationLossyCompressionQuality] = Prefs[Pref.jpegQuality] }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// Copies a capture to the save folder under its `fileName`, never overwriting an existing file.
    @MainActor @discardableResult
    static func save(_ item: CaptureItem) throws -> URL {
        let folder = saveDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The names never run out, so there is always a first free one.
        let destination = saveNames(for: item.fileName).lazy.map { folder.appendingPathComponent($0) }
            .first { !FileManager.default.fileExists(atPath: $0.path) }!
        try FileManager.default.copyItem(at: item.url, to: destination)
        return destination
    }

    /// The copy of `item` that `save` already put in the save folder, if its bytes still match the capture.
    /// Looks where `save` would have written it, up to the first free name.
    @MainActor static func savedCopy(of item: CaptureItem) -> URL? {
        let folder = saveDirectory
        for name in saveNames(for: item.fileName) {
            let candidate = folder.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: candidate.path) else { return nil }
            if FileManager.default.contentsEqual(atPath: candidate.path, andPath: item.url.path) { return candidate }
        }
        return nil
    }

    /// The names `save` tries for a copy of `fileName`, in order: "name.ext", then "name 2.ext", "name 3.ext" and so on.
    private static func saveNames(for fileName: String) -> some Sequence<String> {
        let name = fileName as NSString
        return (1...).lazy.map { $0 == 1 ? fileName : "\(name.deletingPathExtension) \($0).\(name.pathExtension)" }
    }

    /// Asks where to save a copy of `url`, replacing a file the user chose to overwrite.
    /// Returns nil when cancelled.
    @MainActor
    static func saveAs(_ url: URL, suggestedName: String) async throws -> URL? {
        guard let destination = await chooseDestination(suggestedName: suggestedName) else { return nil }
        try copy(url, to: destination)
        return destination
    }

    /// The save panel alone, for a file that does not exist yet (an export still to run). Returns nil when cancelled.
    /// The panel needs Screenme active; focus goes back afterwards.
    @MainActor
    static func chooseDestination(suggestedName: String) async -> URL? {
        let panel = destinationPanel(suggestedName: suggestedName)
        let previous = FocusKeeper.frontmostExternal()
        FocusKeeper.activateSelf()
        let response = panel.runModal()
        await FocusKeeper.restore(previous)
        return response == .OK ? panel.url : nil
    }

    /// The save panel as a sheet on `window`, for an export from that window. A free-standing modal panel can open
    /// behind other apps while it blocks every Screenme window, which looks like a freeze. Returns nil when cancelled.
    @MainActor
    static func chooseDestination(suggestedName: String, attachedTo window: NSWindow) async -> URL? {
        let panel = destinationPanel(suggestedName: suggestedName)
        FocusKeeper.activateSelf()
        window.makeKeyAndOrderFront(nil)
        let response = await panel.beginSheetModal(for: window)
        return response == .OK ? panel.url : nil
    }

    @MainActor
    private static func destinationPanel(suggestedName: String) -> NSSavePanel {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.directoryURL = saveDirectory
        panel.canCreateDirectories = true
        if let type = UTType(filenameExtension: (suggestedName as NSString).pathExtension) { panel.allowedContentTypes = [type] }
        return panel
    }

    /// Copies `url` to `destination`, replacing a file the user chose to overwrite.
    static func copy(_ url: URL, to destination: URL) throws {
        if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
        try FileManager.default.copyItem(at: url, to: destination)
    }
}

enum Clipboard {
    /// One pasteboard item holding the image data and the file: two items make some apps paste twice or paste a file icon.
    static func copyImage(at url: URL, to board: NSPasteboard = .general) {
        guard let data = try? Data(contentsOf: url) else { return }
        board.clearContents()
        let entry = NSPasteboardItem()
        entry.setData(data, forType: NSPasteboard.PasteboardType(ImageFormat(of: url).type.identifier))
        entry.setString(url.absoluteString, forType: .fileURL)
        board.writeObjects([entry])
    }

    static func copyFiles(_ urls: [URL]) {
        let board = NSPasteboard.general
        board.clearContents()
        board.writeObjects(urls.map { $0 as NSURL })
    }

    static func copyText(_ text: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
    }

    @MainActor static func copy(_ item: CaptureItem) {
        switch item.kind {
        case .image: copyImage(at: item.outgoingFile())
        case .video: copyFiles([item.outgoingFile()])
        case .gif: copyGIF(at: item.outgoingFile())
        }
    }

    /// The file plus its GIF data, so apps that paste files keep it and chat apps animate it.
    private static func copyGIF(at url: URL) {
        let board = NSPasteboard.general
        board.clearContents()
        let entry = NSPasteboardItem()
        entry.setString(url.absoluteString, forType: .fileURL)
        if let data = try? Data(contentsOf: url) {
            entry.setData(data, forType: NSPasteboard.PasteboardType(UTType.gif.identifier))
        }
        board.writeObjects([entry])
    }
}

enum Sounds {
    static func shutter() {
        guard Prefs[Pref.playSounds] else { return }
        let path = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif"
        (NSSound(contentsOfFile: path, byReference: true) ?? NSSound(named: "Tink"))?.play()
    }
}
