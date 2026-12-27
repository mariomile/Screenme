import Foundation

/// One finished capture: a file in `Storage.directory`.
struct CaptureItem: Identifiable, Hashable {
    /// GIFs come from recordings: they follow the recording preferences and sit under Recordings in the Library.
    enum Kind: String, Codable { case image, video, gif }

    let id: UUID
    var url: URL
    let kind: Kind
    let date: Date
    /// The name the user gave it in the Library. The file keeps its own, so whatever points at it goes on working;
    /// copies that leave (Save, a drag, a pasted video) get this one.
    var name: String?
    /// The app and window it was taken of, when known.
    var source: CaptureSource?

    init(url: URL, kind: Kind, id: UUID = UUID(), date: Date = Date(), name: String? = nil, source: CaptureSource? = nil) {
        self.id = id
        self.url = url
        self.kind = kind
        self.date = date
        self.name = name
        self.source = source
    }

    /// With the name it has in the Library now: a card, a pin or an editor may hold the capture from before it was named.
    @MainActor var named: CaptureItem {
        var item = self
        if let known = CaptureHistory.shared.items.first(where: { $0.id == id }) { item.name = known.name }
        return item
    }

    /// The file name for a copy that leaves: the user's name for it, made safe for a file, or the file's own.
    var fileName: String {
        let safe = name?.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
            .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".")))
        guard let safe, !safe.isEmpty else { return url.lastPathComponent }
        return "\(safe).\(url.pathExtension)"
    }

    /// The file to hand to another app: a copy with the user's name when it has one, else the capture itself.
    func outgoingFile() -> URL {
        guard fileName != url.lastPathComponent else { return url }
        // Its own folder: two captures dragged together may have the same name.
        let folder = TemporaryCopies.folder.appendingPathComponent(id.uuidString, isDirectory: true)
        return TemporaryCopies.copy(url, named: fileName, in: folder) ?? url
    }
}

/// Where a capture came from.
struct CaptureSource: Codable, Hashable {
    var app: String
    var bundleID: String?
    var window: String?

    /// The captures of one app go together under this in the Library.
    var key: String { bundleID ?? app }
}

extension Notification.Name {
    /// A capture file changed on disk (the editor saved over it). `object` is the file URL.
    static let captureUpdated = Notification.Name("ScreenmeCaptureUpdated")
}
