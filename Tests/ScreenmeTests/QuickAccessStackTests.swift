import XCTest
@testable import Screenme

/// Tucking the Quick Access stack into the screen edge and bringing it back, with real windows.
@MainActor
final class QuickAccessStackTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        // Tucked cards go at once, so no slide-out reaches into the next test.
        if let screen = NSScreen.main {
            QuickAccess.shared.setTucked(true, on: screen)
            QuickAccess.shared.clear(screen)
        }
        try FileManager.default.removeItem(at: folder)
    }

    func testTuckedCardsComeBack() async throws {
        let screen = try XCTUnwrap(NSScreen.main)
        for index in 0..<3 { show(index, on: screen) }
        try await settle { self.cards(on: screen) == 3 }

        QuickAccess.shared.setTucked(true, on: screen)
        try await settle { self.cards(on: screen) == 0 }

        QuickAccess.shared.setTucked(false, on: screen)
        try await settle { self.cards(on: screen) == 3 }
    }

    func testANewCaptureBringsTheStackBackAndClearEmptiesATuckedOne() async throws {
        let screen = try XCTUnwrap(NSScreen.main)
        show(0, on: screen)
        QuickAccess.shared.setTucked(true, on: screen)
        try await settle { self.cards(on: screen) == 0 }

        show(1, on: screen)
        try await settle { self.cards(on: screen) == 2 }

        QuickAccess.shared.setTucked(true, on: screen)
        QuickAccess.shared.clear(screen)
        try await settle { NSApp.windows.allSatisfy { !($0 is FloatingPanel) || !$0.isVisible } }
    }

    private func show(_ index: Int, on screen: NSScreen) {
        let context = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let image = context.makeImage()!
        let url = folder.appendingPathComponent("\(index).png")
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
        QuickAccess.shared.show(CaptureItem(url: url, kind: .image), preview: image, file: Task { url })
    }

    /// Cards at rest on `screen`: visible, opaque and inside its edges. The stack's controls are smaller than a card.
    private func cards(on screen: NSScreen) -> Int {
        NSApp.windows.filter { $0 is FloatingPanel && $0.isVisible && $0.screen == screen && $0.alphaValue > 0.99 && $0.frame.height > 100 }.count
    }

    private func settle(_ condition: @escaping () -> Bool, line: UInt = #line) async throws {
        for _ in 0..<60 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(condition(), line: line)
    }
}
