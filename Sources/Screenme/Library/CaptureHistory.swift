import AppKit

/// Recent captures, newest first. Thumbnails refresh on `.captureUpdated`.
/// The index is a small JSON file in Application Support;
/// the captures themselves stay in `Storage.directory`.
@MainActor
final class CaptureHistory: ObservableObject {
    static let shared = CaptureHistory()

    @Published private(set) var items: [CaptureItem] = []
    /// Bumped when a file changes on disk, so thumbnails of that file regenerate.
    @Published private(set) var revisions: [URL: Int] = [:]

    struct Entry: Codable, Equatable {
        var id: UUID
        var path: String
        var kind: CaptureItem.Kind
        var date: Date
        var name: String?
        var source: CaptureSource?
    }

    private let indexURL: URL
    /// Screenme's own captures folder: expired captures in it go to the Trash. Files anywhere else are never touched.
    private let capturesDirectory: URL
    private let writer = DispatchQueue(label: "dev.mariomiletta.Screenme.history", qos: .utility)
    /// Moves one file to the Trash. Tests replace it.
    var moveToTrash: (URL) throws -> Void = Sidecar.moveToTrash

    private convenience init() {
        // Making the captures folder makes the folder of the index too.
        let captures = Storage.directory
        self.init(indexURL: ScreenmePaths.support.appendingPathComponent("history.json"), capturesDirectory: captures)
    }

    /// Tests pass their own index file and captures folder.
    init(indexURL: URL, capturesDirectory: URL) {
        self.indexURL = indexURL
        self.capturesDirectory = capturesDirectory.standardizedFileURL
        items = Self.load(from: indexURL)

        NotificationCenter.default.addObserver(forName: .captureUpdated, object: nil, queue: .main) { [weak self] note in
            let url = note.object as? URL
            MainActor.assumeIsolated { if let url { self?.revisions[url, default: 0] += 1 } }
        }
    }

    // MARK: Changes

    /// Inserts a capture at the top. A capture already in the index (same file) moves to the top.
    func add(_ item: CaptureItem) {
        items.removeAll { $0.id == item.id || $0.url == item.url }
        items.insert(item, at: 0)
        save()
    }

    /// Gives a capture the user's name; an empty one goes back to the file's.
    func rename(_ id: UUID, to name: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        items[index].name = name.isEmpty ? nil : name
        save()
    }

    /// The newest image capture older than `item`, for "Compare with Previous".
    func previousImage(before item: CaptureItem) -> CaptureItem? {
        items.first { $0.kind == .image && $0.id != item.id && $0.date < item.date }
    }

    /// Removes the entry only; the file stays where it is.
    func remove(_ item: CaptureItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    /// Moves the file and its sidecars to the Trash and removes the entry.
    func trash(_ item: CaptureItem) {
        Sidecar.trash(with: item.url, moveToTrash: moveToTrash)
        remove(item)
    }

    /// Drops entries older than `Pref.historyDays` (0 keeps everything) and entries whose file is gone.
    /// An expired capture in Screenme's own captures folder goes to the Trash with its sidecars, and so do the sidecars
    /// of one that was deleted in Finder; a file anywhere else (the user's save folder) stays where it is.
    func prune(now: Date = Date()) {
        let days = Prefs[Pref.historyDays]
        let cutoff = days > 0 ? Calendar.current.date(byAdding: .day, value: -days, to: now) : nil
        var kept: [CaptureItem] = []
        for item in items {
            if let cutoff, item.date < cutoff {
                if isOwnCapture(item.url) { Sidecar.trash(with: item.url, moveToTrash: moveToTrash) }
                continue
            }
            if FileManager.default.fileExists(atPath: item.url.path) {
                kept.append(item)
            } else if isOwnCapture(item.url) {
                Sidecar.trash(with: item.url, moveToTrash: moveToTrash)
            }
        }
        guard kept.count != items.count else { return }
        items = kept
        save()
    }

    private func isOwnCapture(_ url: URL) -> Bool {
        url.standardizedFileURL.deletingLastPathComponent().path == capturesDirectory.path
    }

    func revision(of url: URL) -> Int { revisions[url] ?? 0 }

    // MARK: Persistence

    private func save() {
        let entries = items.map { Entry(id: $0.id, path: $0.url.path, kind: $0.kind, date: $0.date, name: $0.name, source: $0.source) }
        let url = indexURL
        writer.async {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            guard let data = try? encoder.encode(entries) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    private static func load(from url: URL) -> [CaptureItem] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url), let entries = try? decoder.decode([Entry].self, from: data) else { return [] }
        return entries.map { entry in
            let url = URL(fileURLWithPath: entry.path)
            // Entries written before GIFs had their own kind stored them as images.
            let kind: CaptureItem.Kind = url.pathExtension.lowercased() == "gif" ? .gif : entry.kind
            return CaptureItem(url: url, kind: kind, id: entry.id, date: entry.date, name: entry.name, source: entry.source)
        }
    }
}
