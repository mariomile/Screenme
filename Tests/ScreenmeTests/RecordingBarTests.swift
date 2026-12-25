import SwiftUI
import XCTest
@testable import Screenme

/// The recording bar is one window from the setup to the controls.
@MainActor
final class RecordingBarTests: XCTestCase {
    func testTheSetupTurnsIntoTheControlsInTheSameWindow() async throws {
        let screen = try XCTUnwrap(NSScreen.main)
        let area = CGRect(x: screen.frame.midX - 200, y: screen.frame.midY, width: 400, height: 200)
        let before = Set(NSApp.windows.map(\.windowNumber))
        let bar = RecordingBar(Color.clear.frame(width: 500, height: 50), near: area, on: screen, takesKeyboard: true)
        defer { bar.close() }
        let window = try XCTUnwrap(NSApp.windows.first { !before.contains($0.windowNumber) && $0 is FloatingPanel })
        let start = bar.frame
        XCTAssertEqual(start.width, 500)
        XCTAssertTrue(window.canBecomeKey)

        bar.settle()
        XCTAssertFalse(window.canBecomeKey, "the keyboard goes back to the user's app")

        bar.turn(into: Color.clear.frame(width: 300, height: 50))
        for _ in 0..<40 where bar.frame.width != 300 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(bar.frame.width, 300)
        XCTAssertEqual(bar.frame.midX, start.midX, accuracy: 1)
        XCTAssertEqual(bar.frame.minY, start.minY)
        XCTAssertTrue(window.isVisible)
    }
}
