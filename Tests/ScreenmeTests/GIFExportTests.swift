import AVFoundation
import XCTest
@testable import Screenme

final class GIFExportTests: XCTestCase {
    func testTheWidthOnlyScalesDown() {
        XCTAssertEqual(GIFExporter.size(for: CGSize(width: 1920, height: 1080), maxWidth: 800), CGSize(width: 800, height: 450))
        XCTAssertEqual(GIFExporter.size(for: CGSize(width: 640, height: 360), maxWidth: 1280), CGSize(width: 640, height: 360))
        XCTAssertEqual(GIFExporter.size(for: CGSize(width: 1921, height: 1081), maxWidth: 0), CGSize(width: 1920, height: 1080), "even")
    }

    func testAVideoBecomesAGIFWithOneFramePerTick() async throws {
        let video = try await TestVideo.makeOffMain(width: 320, height: 180, seconds: 1)
        let gif = FileManager.default.temporaryDirectory.appendingPathComponent("screenme-\(UUID().uuidString).gif")
        defer { [video, gif].forEach { try? FileManager.default.removeItem(at: $0) } }
        try await GIFExporter.export(video, to: gif, fps: 10, maxWidth: 160)
        let image = try XCTUnwrap(CGImageSourceCreateWithURL(gif as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(image), 10, "1 s at 10 fps, and the moving block changes every tick")
        let last = try XCTUnwrap(CGImageSourceCreateImageAtIndex(image, 9, nil))
        XCTAssertEqual([last.width, last.height], [160, 90])
    }
}
