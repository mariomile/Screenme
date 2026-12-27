import Combine
import SwiftUI

/// What the sidebar can show.
enum LibrarySection: Hashable {
    case all, screenshots, recordings
    case category(CaptureCategory)
    /// By `CaptureSource.key`.
    case app(String)
}

enum LibraryLayout: String { case grid, list }

enum LibrarySort: String, CaseIterable, Identifiable {
    case newest, oldest, name

    var id: Self { self }
    var title: String {
        switch self {
        case .newest: "Newest First"
        case .oldest: "Oldest First"
        case .name: "Name"
        }
    }
}

extension Pref {
    static let libraryLayout = PrefKey(name: "libraryLayout", defaultValue: LibraryLayout.grid)
    static let librarySort = PrefKey(name: "librarySort", defaultValue: LibrarySort.newest)
    static let libraryInspector = PrefKey(name: "libraryInspector", defaultValue: true)
}

/// A capture with what the Library knows about it, as the grid, the list and the inspector show it.
struct LibraryEntry: Identifiable {
    let item: CaptureItem
    let analysis: CaptureAnalysis?
    let media: Media?
    /// Goes up when the file changes, for a fresh thumbnail.
    let revision: Int

    var id: UUID { item.id }
    /// The user's name, else the model's title, else the window it was taken of, else the file's name.
    var title: String {
        item.name ?? analysis?.title ?? item.source?.window ?? item.url.deletingPathExtension().lastPathComponent
    }
    /// In pixels.
    var size: CGSize? { analysis?.size ?? media?.size }
    var duration: TimeInterval? { analysis?.duration ?? media?.duration }
    /// Width over height.
    var aspect: CGFloat { size.map { $0.height > 0 ? $0.width / $0.height : 1.6 } ?? 1.6 }

    var kindTitle: String {
        switch item.kind {
        case .image: "Screenshot"
        case .video: "Recording"
        case .gif: "GIF"
        }
    }
    /// "Safari · Today, 15:02".
    var subtitle: String { [item.source?.app, taken].compactMap { $0 }.joined(separator: " · ") }
    var taken: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: item.date)
    }
}

/// The state of the Library window: what is shown, in what order, and what is selected.
@MainActor
final class LibraryModel: ObservableObject {
    struct App: Identifiable, Equatable {
        let source: CaptureSource
        let count: Int
        var id: String { source.key }
    }

    @Published var section = LibrarySection.all { didSet { refresh() } }
    @Published var query = "" { didSet { refresh() } }
    @Published var sort = Prefs[Pref.librarySort] { didSet { Prefs[Pref.librarySort] = sort; refresh() } }
    @Published var selection: Set<UUID> = [] { didSet { if selection != oldValue { isRenaming = false } } }
    /// The selected capture's name is being edited in the inspector.
    @Published var isRenaming = false

    @Published private(set) var entries: [LibraryEntry] = []
    @Published private(set) var counts: [LibrarySection: Int] = [:]
    @Published private(set) var categories: [CaptureCategory] = []
    @Published private(set) var apps: [App] = []

    let history: CaptureHistory
    let index: LibraryIndex
    private var subscriptions: Set<AnyCancellable> = []

    init(history: CaptureHistory, index: LibraryIndex) {
        self.history = history
        self.index = index
        // After the change: these publish before their value is set.
        Publishers.MergeMany(history.$items.map { _ in }.eraseToAnyPublisher(), history.$revisions.map { _ in }.eraseToAnyPublisher(),
                             index.$analyses.map { _ in }.eraseToAnyPublisher(), index.$media.map { _ in }.eraseToAnyPublisher())
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.refresh() }
            .store(in: &subscriptions)
        refresh()
        // The newest one, so its details show and the keys work at once.
        selection = Set(entries.prefix(1).map(\.id))
    }

    var tokens: [String] { CaptureSearch.tokens(query) }
    var selected: [LibraryEntry] { entries.filter { selection.contains($0.id) } }

    var title: String {
        switch section {
        case .all: "All Captures"
        case .screenshots: "Screenshots"
        case .recordings: "Recordings"
        case .category(let category): category.title
        case .app(let key): apps.first { $0.id == key }?.source.app ?? "App"
        }
    }

    /// Selects a capture wherever it is, leaving the search or the section when it is not in them.
    func reveal(_ id: UUID) {
        if !entries.contains(where: { $0.id == id }) {
            query = ""
            section = .all
        }
        selection = [id]
    }

    func entry(_ item: CaptureItem) -> LibraryEntry {
        LibraryEntry(item: item, analysis: index.analyses[item.id], media: index.media[item.id], revision: history.revision(of: item.url))
    }

    private func refresh() {
        let items = history.items, analyses = index.analyses, tokens = tokens
        count(items, analyses)
        let found = items.filter { includes($0, analyses[$0.id]) && CaptureSearch.matches(tokens, $0, analyses[$0.id]) }.map(entry)
        entries = switch sort {
        case .newest: found.sorted { $0.item.date > $1.item.date }
        case .oldest: found.sorted { $0.item.date < $1.item.date }
        case .name: found.map { ($0, $0.title) }.sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }.map(\.0)
        }
        let shown = selection.intersection(entries.map(\.id))
        if shown != selection { selection = shown }
    }

    private func includes(_ item: CaptureItem, _ analysis: CaptureAnalysis?) -> Bool {
        switch section {
        case .all: true
        case .screenshots: item.kind == .image
        case .recordings: item.kind != .image
        case .category(let category): analysis?.category == category
        case .app(let key): item.source?.key == key
        }
    }

    private func count(_ items: [CaptureItem], _ analyses: [UUID: CaptureAnalysis]) {
        var counts: [LibrarySection: Int] = [.all: items.count]
        var sources: [String: CaptureSource] = [:]
        for item in items {
            counts[item.kind == .image ? .screenshots : .recordings, default: 0] += 1
            if let category = analyses[item.id]?.category { counts[.category(category), default: 0] += 1 }
            if let source = item.source {
                counts[.app(source.key), default: 0] += 1
                sources[source.key] = sources[source.key] ?? source
            }
        }
        self.counts = counts
        categories = CaptureCategory.allCases.filter { counts[.category($0)] != nil }
        apps = sources.values.map { App(source: $0, count: counts[.app($0.key)] ?? 0) }
            .sorted { ($1.count, $0.source.app) < ($0.count, $1.source.app) }
    }

    // MARK: Actions

    /// Runs `action` on the selection: on each capture where that makes sense, else on the only one selected.
    func perform(_ action: CaptureAction) {
        let items = selected.map(\.item)
        // The capture that takes the place of the ones going, so the keys carry on from there.
        if action == .trash, let last = entries.lastIndex(where: { selection.contains($0.id) }) {
            let next = entries[last...].first { !selection.contains($0.id) } ?? entries[..<last].last { !selection.contains($0.id) }
            selection = Set([next].compactMap { $0?.id })
        }
        guard items.count != 1 else {
            Task { await action.perform(items[0]) }
            return
        }
        guard !items.isEmpty else { return }
        switch action {
        case .copy:
            Clipboard.copyFiles(items.map { $0.outgoingFile() })
            action.confirm()
        case .save:
            let saved = items.compactMap { try? Storage.save($0) }
            guard saved.count == items.count else { return Feedback.failure("Could not save") }
            action.confirm(savedTo: saved[0])
        case .reveal:
            NSWorkspace.shared.activateFileViewerSelecting(items.map(\.url))
        case .trash:
            items.forEach(history.trash)
            action.confirm()
        default:
            break
        }
    }

    /// What `perform` can do with several captures at once.
    static let actionsForMany: [CaptureAction] = [.copy, .save, .reveal, .trash]

    func rename(_ entry: LibraryEntry, to name: String) {
        isRenaming = false
        // Return on a title Screenme worked out does not make it the user's.
        if name != entry.title { history.rename(entry.id, to: name) }
    }

    /// Return in the grid: the name is edited in the inspector.
    func startRenaming() {
        guard selection.count == 1 else { return }
        Prefs[Pref.libraryInspector] = true
        isRenaming = true
    }
}
