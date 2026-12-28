import AVFoundation
import XCTest
@testable import Studio

/// What would cost work if it broke: edits that come back when the recording is opened again, the length of the exported
/// file, and sound that stays with the picture after a cut and a speed change.
@MainActor
final class VideoEditorTests: XCTestCase {
    private var folder: URL!
    private let suite = "dev.mariomiletta.ScreenmeTests.\(UUID().uuidString)"
    private let deliver = StudioHost.deliver

    /// A recording that is green and silent for two seconds, then red with a tone for two: the moment the picture turns
    /// red is the moment the sound starts, before and after any edit.
    override func setUp() async throws {
        StudioHost.defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let green = try await TestVideo.makeOffMain(width: 640, height: 400, seconds: 2)
        let red = try await Task.detached { try TestVideo.make(width: 640, height: 400, seconds: 2, color: (200, 0, 0), tone: true) }.value
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let movie = AVMutableComposition()
        let start = CMTime(value: 2, timescale: 1), range = CMTimeRange(start: .zero, duration: start)
        try await movie.insertTimeRange(range, of: AVURLAsset(url: green), at: .zero)
        try await movie.insertTimeRange(range, of: AVURLAsset(url: red), at: start)
        let session = try XCTUnwrap(AVAssetExportSession(asset: movie, presetName: AVAssetExportPresetHighestQuality))
        try await session.export(to: folder.appendingPathComponent(RecordingFiles.screen), as: .mov)
        for file in [green, red] { try? FileManager.default.removeItem(at: file) }
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        StudioHost.defaults.removePersistentDomain(forName: suite)
        StudioHost.defaults = .standard
        StudioHost.deliver = deliver
    }

    func testEditsComeBackWhenTheRecordingIsOpenedAgain() async throws {
        let first = try await open()
        first.splitClip(at: 1)
        let clip = try XCTUnwrap(first.clipTimeline.segments.last)
        first.setClipSpeed(2, forClipID: clip.id)
        first.cutSourceRanges([0.2...0.6], actionName: "Cut")
        first.addRedaction(atEditorTime: 0.7)
        first.addText(atEditorTime: 0.7)
        let edits = first.editDocument
        // Closing the window saves at once, without waiting for the pause after the last change.
        first.teardown()

        let second = try await open()
        XCTAssertEqual(second.editDocument, edits)
        XCTAssertEqual(second.clipTimeline.segments.count, 3)
        XCTAssertEqual(second.duration, 0.6 + 1.5, accuracy: 0.05)
        second.teardown()
    }

    func testLookingAtARecordingLeavesNoEdits() async throws {
        try await open().teardown()
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("edit.json").path))
    }

    func testCutsAndSpeedKeepSoundWithThePicture() async throws {
        let model = try await open()
        // Half a second goes from the first clip and the second plays twice as fast: red and tone move from 2 s to 1 s.
        model.splitClip(at: 1)
        model.cutSourceRanges([0.25...0.75], actionName: "Cut")
        let fast = try XCTUnwrap(model.clipTimeline.segments.first { abs($0.sourceStart - 1) < 0.05 })
        model.setClipSpeed(2, forClipID: fast.id)

        let file = try await export(model)
        defer { try? FileManager.default.removeItem(at: file) }
        let asset = AVURLAsset(url: file)
        let length = try await asset.load(.duration).seconds
        XCTAssertEqual(length, 0.5 + 1.5, accuracy: 0.1)
        XCTAssertEqual(length, model.duration, accuracy: 0.1)

        let before = try await TestVideo.pixel(of: file, at: 0.9, x: 320, y: 200)
        let after = try await TestVideo.pixel(of: file, at: 1.1, x: 320, y: 200)
        XCTAssertGreaterThan(before.g, before.r + 50)
        XCTAssertGreaterThan(after.r, after.g + 50)
        let sound = try await firstSound(in: asset)
        XCTAssertEqual(sound, 1, accuracy: 0.08)
        model.teardown()
    }

    /// A word cut from the script leaves the video and its caption, and undo brings both back.
    func testCuttingAWordTakesItsFootageAndItsCaption() async throws {
        let first = try await open()
        first.splitClip(at: 2)
        first.teardown()
        let file = folder.appendingPathComponent("edit.json")
        var edits = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        edits["subtitleWords"] = [["text": "Ciao", "start": 0.2, "end": 1.2], ["text": " ehm", "start": 1.2, "end": 1.6],
                                  ["text": " Mario", "start": 1.6, "end": 2.6]]
        edits["subtitleCues"] = [["id": UUID().uuidString, "text": "Ciao ehm Mario", "start": 0.2, "end": 2.6]]
        try JSONSerialization.data(withJSONObject: edits).write(to: file)

        let model = try await open()
        let length = model.duration
        model.cutTranscriptWords(in: 1...1)
        XCTAssertEqual(model.duration, length - 0.4, accuracy: 0.02)
        XCTAssertFalse(model.transcriptWordSurvives(1))
        // Said without a pause, the word touches both clips: the script still strikes it out.
        XCTAssertEqual(model.transcriptWordSpans.map(\.index), [0, 2])
        XCTAssertTrue(model.transcriptWordSurvives(0) && model.transcriptWordSurvives(2))
        XCTAssertEqual(model.subtitleCues.map(\.text), ["Ciao Mario"])

        model.undo()
        XCTAssertEqual(model.duration, length, accuracy: 0.02)
        XCTAssertEqual(model.subtitleCues.map(\.text), ["Ciao ehm Mario"])
        model.teardown()
    }

    /// Pixelate hides something: the frame it was added on, which can be a little older than the playhead, must hide it too.
    func testPixelateCoversTheFrameItWasAddedOn() async throws {
        let model = try await open()
        model.addRedaction(atEditorTime: 1.01)
        let filter = try XCTUnwrap(RecordingRedactionFrameFilter(redactions: model.redactions))
        model.teardown()

        let shown = (1.01 * 60).rounded(.down) / 60
        XCTAssertLessThan(try stripesLeft(in: filter.apply(to: stripes(), atSourceTime: shown), row: 200), 0.3)
        XCTAssertEqual(try stripesLeft(in: filter.apply(to: stripes(), atSourceTime: shown), row: 20), 1, "outside the region")
        XCTAssertEqual(try stripesLeft(in: filter.apply(to: stripes(), atSourceTime: 0.9), row: 200), 1, "before it")
    }

    /// Edits this version cannot read are kept, with the media they use, and never overwritten.
    func testUnreadableEditsAreSetAside() async throws {
        let edits = folder.appendingPathComponent("edit.json"), media = folder.appendingPathComponent("media")
        try Data("{\"clips\":1}".utf8).write(to: edits)
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        try Data("logo".utf8).write(to: media.appendingPathComponent("logo.png"))

        let model = try await open()
        XCTAssertNotNil(model.unreadableEditsError)
        model.splitClip(at: 1)
        model.teardown()
        try await Task.sleep(for: .milliseconds(300))

        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let kept = try XCTUnwrap(names.first { $0.hasPrefix("edit.unreadable-") })
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent(kept), encoding: .utf8), "{\"clips\":1}")
        XCTAssertTrue(names.contains("edit.json"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: media.appendingPathComponent("logo.png").path))
    }

    /// Black and white columns two pixels wide.
    private func stripes() throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 640, 400, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
        let buffer = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let pixels = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        for y in 0..<400 {
            for x in 0..<640 {
                for channel in 0..<4 {
                    pixels[y * CVPixelBufferGetBytesPerRow(buffer) + x * 4 + channel] = channel == 3 || x / 2 % 2 == 0 ? 255 : 0
                }
            }
        }
        return buffer
    }

    /// How much of the stripes the middle of `row` still shows: the share of pixels unlike the one two to their right.
    /// Pixelated blocks can be black beside white, so a few differ at their edges.
    private func stripesLeft(in buffer: CVPixelBuffer, row: Int) throws -> Double {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let pixels = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
            + row * CVPixelBufferGetBytesPerRow(buffer)
        let middle = 280..<360
        return Double(middle.filter { abs(Int(pixels[$0 * 4]) - Int(pixels[($0 + 2) * 4])) > 128 }.count) / Double(middle.count)
    }

    private func open() async throws -> RecordingStudioModel {
        let model = RecordingStudioModel(folder: folder, title: "Test")
        await model.load()
        XCTAssertNil(model.loadError)
        XCTAssertTrue(model.isLoaded)
        return model
    }

    private func export(_ model: RecordingStudioModel) async throws -> URL {
        StudioHost.deliver = { file, _ in file }
        model.export(settings: VideoCompressionSettings())
        let deadline = Date().addingTimeInterval(60)
        while model.exportState.isExporting, Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
        guard case .finished(let file) = model.exportState else {
            XCTFail("The export ended as \(model.exportState)")
            throw CocoaError(.fileWriteUnknown)
        }
        return file
    }

    /// When the first audible sample plays.
    private func firstSound(in asset: AVURLAsset) async throws -> Double {
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let track = try XCTUnwrap(tracks.first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1,
        ])
        reader.add(output)
        reader.startReading()
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            var samples = [Int16](repeating: 0, count: CMBlockBufferGetDataLength(block) / 2)
            samples.withUnsafeMutableBytes {
                _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
            }
            if let index = samples.firstIndex(where: { abs(Int($0)) > 1500 }) {
                return CMSampleBufferGetPresentationTimeStamp(buffer).seconds + Double(index) / 48000
            }
        }
        throw CocoaError(.fileReadCorruptFile)
    }
}
