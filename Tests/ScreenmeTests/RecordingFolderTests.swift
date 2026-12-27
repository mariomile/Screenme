import AVFoundation
import XCTest
@testable import Screenme

/// The folder a recording is written in: what is left of it when it stops, and what comes back after a crash.
final class RecordingFolderTests: PrefsSandboxTestCase {
    private var captures: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        captures = try temporaryFolder()
    }

    /// A recording as it is while it runs.
    private func running(_ name: String, tracks: Bool = true) async throws -> RecordingFolder {
        try RecordingFolder.create(for: captures.appendingPathComponent(name))
        let folder = RecordingFolder(capture: captures.appendingPathComponent(name))
        try FileManager.default.moveItem(at: await TestVideo.makeOffMain(width: 320, height: 200, seconds: 2), to: folder.video)
        try events.json().write(to: folder.events)
        if tracks {
            try FileManager.default.moveItem(at: await TestVideo.makeOffMain(width: 320, height: 200, seconds: 2), to: folder.screen)
            try FileManager.default.moveItem(at: await TestVideo.makeOffMain(width: 160, height: 120, seconds: 1), to: folder.camera)
            var manifest = CaptureManifest()
            manifest.pixelScale = 2
            folder.write(manifest)
        }
        return folder
    }

    private var events: RecordingEvents {
        var track = CursorTrack(hidden: false)
        for (time, x) in [(0.0, 10.0), (0.5, 40), (1, 80), (1.5, 100)] { track.add(time: time, x: x, y: 50) }
        track.down = [0.5]
        track.up = [1.2]
        return RecordingEvents(width: 160, height: 100, events: [.shortcut("⌘⇧K", time: 0.3), .click(at: CGPoint(x: 80, y: 50), button: .right, time: 1.4)],
                               cursor: track)
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    func testAStoppedRecordingIsOneFileWithItsTracksHiddenBesideIt() async throws {
        let folder = try await running("Take.mp4")
        try folder.deliver()
        await folder.completeManifest(marks: [])

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(at: captures, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .map(\.lastPathComponent), ["Take.mp4"])
        XCTAssertEqual(folder.url.lastPathComponent, ".Take.mp4.screenmerec")
        XCTAssertFalse(exists(folder.events))
        let manifest = try CaptureManifest.decoder.decode(CaptureManifest.self, from: Data(contentsOf: folder.manifest))
        XCTAssertEqual(manifest.duration, 2, accuracy: 0.1)
        XCTAssertEqual(manifest.pixelScale, 2)
        XCTAssertEqual([manifest.cameraWidth, manifest.cameraHeight], [160, 120])
    }

    func testWithoutTracksNothingIsLeftBesideTheVideo() async throws {
        let folder = try await running("Take.mp4", tracks: false)
        try folder.deliver()
        XCTAssertTrue(exists(folder.capture))
        XCTAssertFalse(exists(folder.url))
    }

    /// A recording without separate tracks is its own screen track, made once: the edits kept beside it stay.
    func testARecordingWithoutTracksGetsAFolderForTheEditorOnce() async throws {
        let recording = try await running("Take.mp4", tracks: false)
        try recording.deliver()
        let events = RecordingEvents(width: 160, height: 90, events: [
            RecordingEvent(time: 0.5, action: .drawing(.pen, .red, box: .init(x: 1, y: 1, width: 5, height: 5), tip: nil)),
            .pin(2, at: CGPoint(x: 1, y: 1), time: 1),
        ])
        let folder = try await RecordingFolder.forEditing(recording.capture, events: events)
        XCTAssertTrue(exists(folder.screen))
        XCTAssertTrue(exists(folder.capture))
        let manifest = try CaptureManifest.decoder.decode(CaptureManifest.self, from: Data(contentsOf: folder.manifest))
        XCTAssertEqual(manifest.marks, [.init(time: 0.5, note: "Drawing"), .init(time: 1, note: "Pin 2")])

        let edits = folder.url.appendingPathComponent("edit.json")
        try Data("{}".utf8).write(to: edits)
        _ = try await RecordingFolder.forEditing(recording.capture, events: events)
        XCTAssertTrue(exists(edits))
    }

    @MainActor
    func testARecordingCutOffByACrashComesBackWithItsEventsAndTracks() async throws {
        let folder = try await running("Cut.mp4")
        let recovered = await RecordingFolder.recover(in: captures)
        XCTAssertEqual(recovered.map(\.url.lastPathComponent), ["Cut.mp4"])
        XCTAssertTrue(exists(folder.capture))
        XCTAssertTrue(exists(folder.screen))
        XCTAssertEqual(RecordingEvents.events(for: recovered[0].url), events)
        XCTAssertTrue(exists(folder.input), "the editor draws the pointer from it")
        let again = await RecordingFolder.recover(in: captures)
        XCTAssertTrue(again.isEmpty, "a finished recording is left alone")
    }

    func testARecordingStillRunningIsLeftAloneAndOneWithNothingToPlayGoesToTheTrash() async throws {
        let folder = try await running("Running.mp4")
        let lock = RecordingFolder.Lock(folder.url)
        try RecordingFolder.create(for: captures.appendingPathComponent("Broken.mp4"))
        let broken = RecordingFolder(capture: captures.appendingPathComponent("Broken.mp4"))
        try Data("not a video".utf8).write(to: broken.video)

        var trashed: [URL] = []
        let recovered = await RecordingFolder.recover(in: captures) { trashed.append($0) }
        XCTAssertTrue(recovered.isEmpty)
        XCTAssertTrue(exists(folder.video))
        XCTAssertEqual(trashed.map(\.lastPathComponent), [broken.url.lastPathComponent])
        withExtendedLifetime(lock) {}
    }

    func testTwoRecordingsNeverShareAFolder() throws {
        let capture = captures.appendingPathComponent("Same.mp4")
        try RecordingFolder.create(for: capture)
        XCTAssertThrowsError(try RecordingFolder.create(for: capture))
    }

    func testTheEditorGetsThePointerTheButtonsAndTheShortcuts() throws {
        let arrow = PointerArtwork(artworkID: "a", imageData: Data([1]), anchorPoint: .init(x: 0, y: 0), referenceSize: .init(width: 1, height: 1))
        let hand = PointerArtwork(artworkID: "h", imageData: Data([2]), anchorPoint: .init(x: 0, y: 0), referenceSize: .init(width: 1, height: 1))
        let input = PointerCaptureFile(events, shapes: .init(artwork: [arrow, hand], changes: [(0, 0), (0.9, 1)]))

        XCTAssertEqual(input.travel.map(\.x), [0.0625, 0.25, 0.5, 0.625])
        XCTAssertEqual(input.travel.map(\.kind), [.move, .drag, .drag, .move])
        XCTAssertEqual(input.travel.map(\.artworkID), ["a", "a", "h", "h"])
        XCTAssertEqual(input.presses.map(\.button), [0, 0, 1, 1])
        XCTAssertEqual(input.presses.map(\.phase), [.down, .up, .down, .up])
        XCTAssertEqual(input.presses[1].x, 0.5, "where the pointer was when the button came up")
        XCTAssertEqual(input.keystrokes, [RecordingKeystrokeEvent(time: 0.3, modifiers: ["⌘", "⇧"], key: "K")])
    }

    /// What a crash leaves behind: a movie nobody finished.
    func testAMovieCanBeReadBeforeItIsFinished() async throws {
        let source = AVURLAsset(url: try await TestVideo.makeOffMain(width: 320, height: 200, seconds: 7))
        let track = try await source.loadTracks(withMediaType: .video)[0]
        let reader = try AVAssetReader(asset: source)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(output)
        reader.startReading()
        let file = try MovieFile(captures.appendingPathComponent("open.mp4"),
                                 tracks: [MovieFile.video(width: 320, height: 200, fps: 30, quality: .high)], start: .zero)
        while let sample = output.copyNextSampleBuffer() {
            try await Task.sleep(for: .milliseconds(4))
            try file.append(sample, of: .screen, at: sample.presentationTimeStamp)
        }
        try await Task.sleep(for: .seconds(1))
        let copy = captures.appendingPathComponent("copy.mp4")
        try FileManager.default.copyItem(at: file.url, to: copy)
        let readable = try await AVURLAsset(url: copy).load(.duration).seconds
        XCTAssertGreaterThan(readable, 3.5)
        let finished = await file.finish(at: CMTime(value: 7, timescale: 1))
        XCTAssertTrue(finished)
    }
}
