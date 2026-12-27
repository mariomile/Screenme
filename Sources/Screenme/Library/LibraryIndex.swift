import Accelerate
import AppKit
import Combine

/// What the Library knows about every capture: its text, category and looks. New and edited captures are read as they
/// come, one at a time at background priority, waiting while a recording runs or the Mac is hot or low on power.
/// Every capture is read (quick) before any goes to the model (slow), newest first, so search covers the whole
/// Library within minutes. One JSON file per capture, and one for its feature print, in Application Support.
@MainActor
final class LibraryIndex: ObservableObject {
    static let shared = LibraryIndex(history: .shared, directory: ScreenmePaths.support.appendingPathComponent("Library", isDirectory: true), isPaused: {
        RecordingController.shared.isRecording || ProcessInfo.processInfo.isLowPowerModeEnabled
            || ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
    })

    @Published private(set) var analyses: [UUID: CaptureAnalysis] = [:]
    /// The shape of captures not read yet, so the grid does not jump as they are.
    @Published private(set) var media: [UUID: Media] = [:]
    /// Captures still to be read, then still to be sorted by the model.
    @Published private(set) var toRead = 0
    @Published private(set) var toSort = 0

    /// How captures are looked at. Tests replace them.
    var read: @Sendable (CaptureItem, CaptureAnalysis?) async -> CaptureAnalyzer.Reading? = { await CaptureAnalyzer.read($0, previous: $1) }
    var sort: @Sendable (CaptureItem, CaptureAnalysis) async -> CaptureAnalysis? = { await CaptureAnalyzer.sort($0, $1) }
    var isModelAvailable: () -> Bool = { CaptureAnalyzer.isModelAvailable }
    /// Between two captures, so the Mac never feels it.
    var spacing = Duration.milliseconds(300)
    var pause = Duration.seconds(4)

    private let history: CaptureHistory
    private let directory: URL
    private let isPaused: @MainActor () -> Bool
    private let writer = DispatchQueue(label: "dev.mariomiletta.Screenme.library", qos: .utility)
    private var loading: Task<Void, Never>?
    private var isLoaded = false
    private var worker: Task<Void, Never>?
    /// Captures whose file changed since they were read.
    private var changed: Set<UUID> = []
    /// Captures that could not be read, left alone until their file changes or Screenme restarts.
    private var unreadable: Set<UUID> = []
    private var subscriptions: Set<AnyCancellable> = []

    init(history: CaptureHistory, directory: URL, isPaused: @escaping @MainActor () -> Bool = { false }) {
        self.history = history
        self.directory = directory
        self.isPaused = isPaused
    }

    /// The saved index, then whatever is missing from it. Waits for the saved part only.
    func load() async {
        if loading == nil { loading = Task { await loadSaved() } }
        await loading?.value
    }

    private func loadSaved() async {
        history.$items.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.sync() }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: .captureUpdated).receive(on: DispatchQueue.main).sink { [weak self] note in
            guard let self, let item = self.history.items.first(where: { $0.url == note.object as? URL }) else { return }
            self.changed.insert(item.id)
            self.unreadable.remove(item.id)
            self.sync()
        }.store(in: &subscriptions)
        let items = history.items, directory = directory
        let saved = await Task.detached(priority: .userInitiated) { () -> (analyses: [UUID: CaptureAnalysis], media: [UUID: Media], changed: Set<UUID>) in
            var analyses: [UUID: CaptureAnalysis] = [:], media: [UUID: Media] = [:], changed: Set<UUID> = []
            for item in items {
                if let data = try? Data(contentsOf: Self.file(item.id, in: directory)),
                   let analysis = try? JSONDecoder().decode(CaptureAnalysis.self, from: data) {
                    analyses[item.id] = analysis
                    if CaptureAnalyzer.modificationDate(of: item.url) != analysis.modified { changed.insert(item.id) }
                } else {
                    media[item.id] = await Media.of(item)
                }
            }
            // Captures that went while nothing was watching, like the ones that expired at launch: their text goes too.
            // An empty history more likely failed to load than lost every capture.
            let live = Set(items.map(\.id.uuidString))
            for file in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            where !live.isEmpty && !live.contains(file.deletingPathExtension().lastPathComponent) {
                try? FileManager.default.removeItem(at: file)
            }
            return (analyses, media, changed)
        }.value
        (analyses, media) = (saved.analyses, saved.media)
        changed.formUnion(saved.changed)
        isLoaded = true
        sync()
    }

    /// Forgets captures that are gone and starts on the ones to look at.
    private func sync() {
        guard isLoaded else { return }
        let live = Set(history.items.map(\.id))
        let gone = Set(analyses.keys).union(media.keys).subtracting(live)
        if !gone.isEmpty, !live.isEmpty {
            analyses = analyses.filter { live.contains($0.key) }
            media = media.filter { live.contains($0.key) }
            for id in gone {
                writer.async { [directory] in
                    try? FileManager.default.removeItem(at: Self.file(id, in: directory))
                    try? FileManager.default.removeItem(at: Self.printFile(id, in: directory))
                }
            }
        }
        count()
        guard worker == nil, toRead + toSort > 0 else { return }
        worker = Task { await work() }
    }

    // MARK: Work

    private func needsReading(_ item: CaptureItem) -> Bool {
        !unreadable.contains(item.id) && (analyses[item.id] == nil || changed.contains(item.id))
    }

    private func needsSorting(_ item: CaptureItem) -> Bool {
        analyses[item.id].map { !$0.sortedByModel && !$0.modelDeclined } ?? false
    }

    private func count() {
        toRead = history.items.count(where: needsReading)
        toSort = isModelAvailable() ? history.items.count(where: needsSorting) : 0
    }

    private func work() async {
        defer { worker = nil }
        while toRead + toSort > 0 {
            guard !isPaused() else {
                try? await Task.sleep(for: pause)
                continue
            }
            if let item = history.items.first(where: needsReading) {
                changed.remove(item.id)
                let read = read, previous = analyses[item.id]
                let reading = await Task.detached(priority: .background) { await read(item, previous) }.value
                if let reading { keep(reading.analysis, print: reading.print, for: item) } else { unreadable.insert(item.id) }
            } else if let item = history.items.first(where: needsSorting), let analysis = analyses[item.id] {
                let sort = sort
                let sorted = await Task.detached(priority: .background) { await sort(item, analysis) }.value
                // An edit meanwhile: it is read again, and sorted after that.
                if let sorted, !changed.contains(item.id) { keep(sorted, print: nil, for: item) }
                // The model is busy: the rest waits for the next capture, or the next launch.
                if sorted == nil, !history.items.contains(where: needsReading) { return }
            }
            count()
            if toRead + toSort > 0 { try? await Task.sleep(for: spacing) }
        }
    }

    private func keep(_ analysis: CaptureAnalysis, print: [Float]?, for item: CaptureItem) {
        guard history.items.contains(where: { $0.id == item.id }) else { return }
        analyses[item.id] = analysis
        media[item.id] = nil
        writer.async { [directory] in
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? JSONEncoder().encode(analysis).write(to: Self.file(item.id, in: directory), options: .atomic)
            if let print { try? print.withUnsafeBytes { Data($0) }.write(to: Self.printFile(item.id, in: directory), options: .atomic) }
        }
    }

    nonisolated private static func file(_ id: UUID, in directory: URL) -> URL { directory.appendingPathComponent("\(id.uuidString).json") }
    nonisolated private static func printFile(_ id: UUID, in directory: URL) -> URL { directory.appendingPathComponent("\(id.uuidString).print") }

    // MARK: Similar

    /// The captures that look like `id`, nearest first.
    func similar(to id: UUID, limit: Int = 6) async -> [UUID] {
        let others = history.items.map(\.id).filter { $0 != id && analyses[$0] != nil }
        // A capture read a moment ago: its print may still be on its way to the disk.
        await withCheckedContinuation { done in writer.async { done.resume() } }
        return await Self.nearest(id, among: others, in: directory, limit: limit)
    }

    /// Off the main actor, and stops when its caller does, as when the selection moves on.
    nonisolated private static func nearest(_ id: UUID, among others: [UUID], in directory: URL, limit: Int) async -> [UUID] {
        func print(_ id: UUID) -> [Float]? {
            guard let data = try? Data(contentsOf: printFile(id, in: directory)), !data.isEmpty else { return nil }
            return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
        guard let target = print(id) else { return [] }
        var near: [(id: UUID, distance: Float)] = []
        for other in others {
            if Task.isCancelled { return [] }
            guard let candidate = print(other), candidate.count == target.count else { continue }
            let distance = vDSP.distanceSquared(target, candidate).squareRoot()
            if distance < alike { near.append((other, distance)) }
        }
        return near.sorted { $0.distance < $1.distance }.prefix(limit).map(\.id)
    }

    /// The distance between feature prints under which two captures count as similar.
    nonisolated static let alike: Float = 0.6
}
