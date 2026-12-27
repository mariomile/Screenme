import SwiftUI
import XCTest
@testable import Screenme

/// What the Library learns about captures, keeps and shows.
@MainActor
final class LibraryTests: PrefsSandboxTestCase {
    private var folder: URL!
    private var history: CaptureHistory!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let folder = try temporaryFolder()
        MainActor.assumeIsolated {
            self.folder = folder
            history = CaptureHistory(indexURL: folder.appendingPathComponent("history.json"), capturesDirectory: folder)
            history.moveToTrash = { try FileManager.default.removeItem(at: $0) }
        }
    }

    private var indexFolder: URL { folder.appendingPathComponent("Library") }

    @discardableResult
    private func add(_ name: String, kind: CaptureItem.Kind = .image, date: Date = .now, source: CaptureSource? = nil) throws -> CaptureItem {
        let url = folder.appendingPathComponent(name)
        try Data(name.utf8).write(to: url)
        let item = CaptureItem(url: url, kind: kind, date: date, source: source)
        history.add(item)
        return item
    }

    /// An index that reads a capture as its file name, with no model.
    private func index(isPaused: @escaping @MainActor () -> Bool = { false }) -> LibraryIndex {
        let index = LibraryIndex(history: history, directory: indexFolder, isPaused: isPaused)
        index.spacing = .zero
        index.pause = .milliseconds(20)
        index.isModelAvailable = { false }
        index.read = { item, previous in Self.reading(item, text: "text of \(item.url.lastPathComponent)", previous: previous) }
        return index
    }

    nonisolated private static func reading(_ item: CaptureItem, text: String, previous: CaptureAnalysis? = nil, print: [Float] = [1, 0]) -> CaptureAnalyzer.Reading? {
        guard let modified = CaptureAnalyzer.modificationDate(of: item.url) else { return nil }
        var analysis = CaptureAnalysis(modified: modified, media: Media(size: CGSize(width: 200, height: 100)), lines: [CaptureTextLine(text: text)], category: .other)
        if let previous, previous.sorting == .byModel { (analysis.category, analysis.sorting) = (previous.category, .byModel) }
        return .init(analysis: analysis, print: print)
    }

    private func waitUntil(_ message: String = "condition not met in time", _ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail(message)
    }

    // MARK: Index

    func testReadsEveryCaptureOnceAndKeepsItAcrossRestarts() async throws {
        let a = try add("a.png")
        let first = index()
        await first.load()
        let b = try add("b.png")
        try await waitUntil { first.analyses.count == 2 }
        XCTAssertEqual(first.analyses[a.id]?.text, "text of a.png")
        XCTAssertEqual(first.toRead, 0)
        let file = indexFolder.appendingPathComponent("\(b.id.uuidString).print")
        try await waitUntil { FileManager.default.fileExists(atPath: file.path) }

        let second = index()
        second.read = { _, _ in XCTFail("read again"); return nil }
        await second.load()
        XCTAssertEqual(second.analyses, first.analyses)
        XCTAssertEqual(second.toRead, 0)
    }

    func testReadsACaptureAgainAfterAnEditAndKeepsTheModelsCategory() async throws {
        let item = try add("a.png")
        let index = index()
        index.isModelAvailable = { true }
        index.sort = { _, analysis in
            var analysis = analysis
            (analysis.category, analysis.sorting) = (.design, .byModel)
            return analysis
        }
        await index.load()
        try await waitUntil { index.analyses[item.id]?.sorting == .byModel }

        index.read = { item, previous in Self.reading(item, text: "edited", previous: previous) }
        NotificationCenter.default.post(name: .captureUpdated, object: item.url)
        try await waitUntil { index.analyses[item.id]?.text == "edited" }
        XCTAssertEqual(index.analyses[item.id]?.category, .design)
    }

    func testAFileChangedWhileScreenmeWasClosedIsReadAgain() async throws {
        let item = try add("a.png")
        let first = index()
        await first.load()
        let saved = indexFolder.appendingPathComponent("\(item.id.uuidString).json")
        try await waitUntil { FileManager.default.fileExists(atPath: saved.path) }
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: item.url.path)

        let second = index()
        second.read = { item, _ in Self.reading(item, text: "changed") }
        await second.load()
        try await waitUntil { second.analyses[item.id]?.text == "changed" }
    }

    func testWaitsWhilePausedThenReadsTheBacklog() async throws {
        try add("a.png")
        var recording = true
        let index = index { recording }
        await index.load()
        try add("b.png")
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertTrue(index.analyses.isEmpty)
        recording = false
        try await waitUntil { index.analyses.count == 2 }
    }

    func testForgetsATrashedCaptureAndGivesUpOnOneItCannotRead() async throws {
        let kept = try add("kept.png"), gone = try add("gone.png"), broken = try add("broken.png")
        let index = index()
        index.read = { item, _ in item.id == broken.id ? nil : Self.reading(item, text: "x") }
        await index.load()
        try await waitUntil { index.toRead == 0 }
        let file = indexFolder.appendingPathComponent("\(gone.id.uuidString).json")
        try await waitUntil { FileManager.default.fileExists(atPath: file.path) }

        history.trash(gone)
        try await waitUntil { Set(index.analyses.keys) == [kept.id] && !FileManager.default.fileExists(atPath: file.path) }
    }

    func testTheTextOfACaptureThatWentWhileNothingWatchedIsRemovedAtLoad() async throws {
        let kept = try add("kept.png"), gone = try add("gone.png")
        let first = index()
        await first.load()
        let files = [kept, gone].map { indexFolder.appendingPathComponent("\($0.id.uuidString).json") }
        try await waitUntil { files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) } }

        let folder = folder!
        let later = CaptureHistory(indexURL: folder.appendingPathComponent("later.json"), capturesDirectory: folder)
        later.add(kept)
        await LibraryIndex(history: later, directory: indexFolder).load()
        try await waitUntil { !FileManager.default.fileExists(atPath: files[1].path) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: files[0].path))
    }

    func testABusyModelIsAskedAgainWithTheNextCapture() async throws {
        let item = try add("a.png")
        let index = index()
        index.isModelAvailable = { true }
        index.sort = { _, _ in nil }
        await index.load()
        try await waitUntil { index.toRead == 0 }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(index.analyses[item.id]?.sorting, .byRules)

        index.sort = { _, analysis in
            var analysis = analysis
            analysis.sorting = .byModel
            return analysis
        }
        try add("b.png")
        try await waitUntil { index.analyses.count == 2 && index.analyses.values.allSatisfy { $0.sorting == .byModel } }
    }

    func testSimilarAreTheNearOnesNearestFirst() async throws {
        let prints: [String: [Float]] = ["a.png": [1, 0], "near.png": [0.9, 0], "nearer.png": [0.95, 0], "far.png": [0, 1]]
        let items = try prints.keys.sorted().map { try add($0) }
        let index = index()
        index.read = { item, _ in Self.reading(item, text: "", print: prints[item.url.lastPathComponent]!) }
        await index.load()
        let last = items.map { indexFolder.appendingPathComponent("\($0.id.uuidString).print") }
        try await waitUntil { last.allSatisfy { FileManager.default.fileExists(atPath: $0.path) } }
        let similar = await index.similar(to: items[0].id)
        XCTAssertEqual(similar, ["nearer.png", "near.png"].compactMap { name in items.first { $0.url.lastPathComponent == name }?.id })
    }

    // MARK: Text, categories

    func testRulesFileByWordsThenByApp() {
        func category(_ app: String?, _ text: String = "", recording: Bool = false) -> CaptureCategory {
            CategoryRules.category(source: app.map { CaptureSource(app: $0) }, text: text, isRecording: recording)
        }
        XCTAssertEqual(category("Safari", "Uncaught TypeError: failed to fetch\nerror"), .error)
        XCTAssertEqual(category("Safari", "Totale ordine: 12,50 €\nPagamento ricevuto"), .receipt)
        XCTAssertEqual(category("Google Chrome"), .website)
        XCTAssertEqual(category("Research Tool"), .other, "arc is not found in research")
        XCTAssertEqual(category("Slack"), .chat)
        XCTAssertEqual(category(nil, "import Foo\nfunc a() { return 1 }"), .code)
        XCTAssertEqual(category(nil, recording: true), .media)
    }

    // MARK: Names

    func testANameIsSavedAndGoesWithTheCopiesThatLeave() throws {
        Prefs[Pref.saveDirectory] = folder.appendingPathComponent("Saved").path
        let source = CaptureSource(app: "Safari", bundleID: "com.apple.Safari", window: "Docs")
        let item = try add("shot.png", source: source)
        XCTAssertEqual(item.outgoingFile(), item.url)

        history.rename(item.id, to: "  Pricing: a/b  ")
        let named = history.items[0]
        XCTAssertEqual(named.name, "Pricing: a/b")
        XCTAssertEqual(named.url, item.url, "the file keeps its name")
        XCTAssertEqual(try Storage.save(named).lastPathComponent, "Pricing- a-b.png")
        let copy = named.outgoingFile()
        XCTAssertEqual(copy.lastPathComponent, "Pricing- a-b.png")
        XCTAssertEqual(try Data(contentsOf: copy), try Data(contentsOf: item.url))

        history.rename(item.id, to: " ")
        XCTAssertNil(history.items[0].name)
    }

    func testNameAndSourceSurviveARestart() async throws {
        let source = CaptureSource(app: "Safari", bundleID: "com.apple.Safari", window: "Docs")
        let item = try add("shot.png", source: source)
        history.rename(item.id, to: "Pricing")
        let file = folder.appendingPathComponent("history.json")
        try await waitUntil { (try? String(contentsOf: file, encoding: .utf8))?.contains("Pricing") == true }
        let reloaded = CaptureHistory(indexURL: file, capturesDirectory: folder)
        XCTAssertEqual(reloaded.items.first?.name, "Pricing")
        XCTAssertEqual(reloaded.items.first?.source, source)
    }

    func testAnIndexFromBeforeTheLibraryStillLoads() throws {
        let file = folder.appendingPathComponent("old.json")
        try Data(#"[{"id":"2F3C6B9E-0F58-4D0B-9F44-1E0D2C0A7E11","path":"/tmp/a.png","kind":"image","date":"2026-10-20T10:00:00Z","text":"x"}]"#.utf8).write(to: file)
        XCTAssertEqual(CaptureHistory(indexURL: file, capturesDirectory: folder).items.count, 1)
    }

    // MARK: Window

    func testSectionsSearchAndSort() async throws {
        let now = Date()
        let safari = CaptureSource(app: "Safari", bundleID: "com.apple.Safari")
        let old = try add("old.png", date: now.addingTimeInterval(-100), source: safari)
        let clip = try add("clip.mp4", kind: .video, date: now.addingTimeInterval(-50))
        let new = try add("new.png", date: now, source: safari)
        let index = index()
        await index.load()
        try await waitUntil { index.analyses.count == 3 }
        let model = LibraryModel(history: history, index: index)

        XCTAssertEqual(model.entries.map(\.id), [new.id, clip.id, old.id])
        XCTAssertEqual(model.counts[.all], 3)
        XCTAssertEqual(model.counts[.recordings], 1)
        XCTAssertEqual(model.apps, [.init(source: safari, count: 2)])
        XCTAssertEqual(model.categories, [.other])

        model.section = .app("com.apple.Safari")
        XCTAssertEqual(model.entries.map(\.id), [new.id, old.id])
        model.selection = [new.id]
        model.query = "text of old"
        XCTAssertEqual(model.entries.map(\.id), [old.id])
        XCTAssertTrue(model.selection.isEmpty, "what is not shown is not selected")

        model.reveal(clip.id)
        XCTAssertEqual(model.section, .all)
        XCTAssertEqual(model.selected.map(\.id), [clip.id])
        model.sort = .name
        XCTAssertEqual(model.entries.map(\.title), ["clip", "new", "old"])
    }

    func testTrashingASelectionRemovesAllOfIt() throws {
        for name in ["a.png", "b.png", "c.png"] { try add(name) }
        let model = LibraryModel(history: history, index: index())
        model.selection = Set(history.items.prefix(2).map(\.id))
        model.perform(.trash)
        XCTAssertEqual(history.items.map(\.url.lastPathComponent), ["a.png"])
        XCTAssertEqual(model.selection, [history.items[0].id], "the next one is selected")
    }

    func testFullRowsSpanTheWidthAndKeepShapes() {
        let frames = LibraryCollectionLayout.grid([1.6, 1.6, 0.5, 9, 1.6, 1.6, 1], width: 700)
        XCTAssertEqual(frames.count, 7)
        let rows = Dictionary(grouping: frames, by: \.minY).sorted { $0.key < $1.key }.map(\.value)
        XCTAssertGreaterThan(rows.count, 1)
        for row in rows.dropLast() { XCTAssertEqual(row.map(\.maxX).max(), 688) }
        for (a, b) in zip(frames, frames.dropFirst()) { XCTAssertGreaterThanOrEqual(b.maxY, a.maxY) }
        XCTAssertTrue(LibraryCollectionLayout.grid([], width: 700).isEmpty)
    }

    func testOnlyScreenshotsJoin() {
        let image = CaptureItem(url: folder, kind: .image), video = CaptureItem(url: folder, kind: .video)
        XCTAssertEqual(ImageJoin.available(for: [image, image]), [.beforeAfter, .sideBySide, .stacked])
        XCTAssertEqual(ImageJoin.available(for: [image, image, image]), [.sideBySide, .stacked])
        XCTAssertEqual(ImageJoin.available(for: [image, video]), [])
        XCTAssertEqual(ImageJoin.available(for: [image]), [])
    }
}
