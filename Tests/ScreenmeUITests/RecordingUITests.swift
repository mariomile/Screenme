import AVFoundation
import XCTest

/// Recordings end to end: a link starts recording an area at once, the same link stops it, the file plays.
@MainActor
final class RecordingUITests: ScreenmeUITestCase {
    func testRecordingAnAreaWritesAVideoOfThatSizeAndLength() async throws {
        launch()
        run("record-screen", area: CGRect(x: 200, y: 200, width: 400, height: 300))
        sleep(3)
        run("record-screen")
        XCTAssertTrue(app.dialogs.firstMatch.waitForExistence(timeout: 10), "a Quick Access card should appear when the recording is done")
        let file = waitForCaptures(1, ofType: "mp4")[0]
        let asset = AVURLAsset(url: file)
        let duration = try await asset.load(.duration).seconds
        XCTAssertGreaterThan(duration, 2, "about three seconds were recorded")
        XCTAssertLessThan(duration, 6)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        assertSize(size, CGSize(width: 400 * backingScale, height: 300 * backingScale))
    }

    func testGIFRecordingWritesAnAnimatedGIFAndNoVideo() {
        prefs["recordingFormat"] = "gif"
        launch()
        run("record-screen", area: CGRect(x: 200, y: 200, width: 320, height: 200))
        // Only frames that change are written, so something has to move: the pointer.
        for step in 0..<20 {
            CGWarpMouseCursorPosition(CGPoint(x: 220 + step * 14, y: 300))
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        run("record-screen")
        let file = waitForCaptures(1, ofType: "gif", timeout: 30)[0]
        // The file appears when its first bytes are written: wait for the finished animation.
        XCTAssertTrue(eventually { CGImageSourceCreateWithURL(file as CFURL, nil).map(CGImageSourceGetCount) ?? 0 > 5 }, "an animation, not a still")
        XCTAssertTrue(eventually { self.newCaptures().allSatisfy { $0.pathExtension == "gif" } }, "the intermediate video is removed")
    }

    func testScreenshotLinksDoNothingWhileRecording() {
        launch()
        run("record-screen", area: CGRect(x: 200, y: 200, width: 300, height: 200))
        sleep(1)
        run("capture-fullscreen")
        sleep(1)
        XCTAssertTrue(newCaptures().allSatisfy { $0.pathExtension == "mp4" }, "no screenshot during a recording")
        run("record-screen")
        waitForCaptures(1, ofType: "mp4", timeout: 15)
    }

    func testTheBarKeepsItsSourceWhenAPickIsCancelledCancelsAndRecords() {
        launch()
        openBar()
        // Another source, then a change of mind: the bar comes back.
        app.buttons["Window"].click()
        XCTAssertTrue(eventually { !self.app.buttons["Window"].exists }, "the bar leaves for the picker")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.buttons["Window"].waitForExistence(timeout: 5), "the bar comes back")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(eventually { !self.app.buttons["Window"].exists }, "Esc closes the bar")

        openBar()
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.buttons["Restart"].waitForExistence(timeout: 10), "the bar turns into the controls")
        XCTAssertFalse(app.buttons["Window"].exists)
        sleep(1)
        run("record-screen")
        waitForCaptures(1, ofType: "mp4", timeout: 15)
        XCTAssertTrue(eventually { !self.app.buttons["Restart"].exists }, "the controls close")
    }

    /// From the bar to the review: point at something, see it on the bar, stop, read the task. The pin has no name here:
    /// a test runner does not describe its windows to Accessibility.
    func testRecordForAgentTurnsWhatWasPointedAtIntoATask() throws {
        let window = showTestWindow("The total is wrong")
        launch()
        openBar()
        app.buttons["Record for Agent"].click()
        let point = app.buttons["Point at an Element"]
        XCTAssertTrue(point.waitForExistence(timeout: 15), "the controls have the element tool")
        point.click()
        let text = globalPoint(CGPoint(x: window.minX + 60, y: window.minY + 44))
        text.click()
        let shot = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Pin 1'")).firstMatch
        XCTAssertTrue(shot.waitForExistence(timeout: 5), "its picture shows on the bar")
        keep(XCUIScreen.main.screenshot(), "pointing")

        run("record-screen")
        let review = app.windows["Tasks for Your Agent"]
        let opened = review.waitForExistence(timeout: 60)
        // macOS asks once per build signature, and only a person may answer.
        let question = XCUIApplication(bundleIdentifier: "com.apple.UserNotificationCenter").staticTexts
            .matching(NSPredicate(format: "value CONTAINS 'speech recognition' OR label CONTAINS 'speech recognition'")).firstMatch
        try XCTSkipIf(!opened && question.exists, "macOS is asking to allow speech recognition for the test build: answer it, then run this again")
        XCTAssertTrue(opened, "the review opens when the report is made")
        XCTAssertTrue(review.staticTexts.matching(NSPredicate(format: "value BEGINSWITH 'Dropped pin 1'")).firstMatch.waitForExistence(timeout: 5))
        keep(review.screenshot(), "review")
        NSPasteboard.general.clearContents()
        review.buttons["Copy Prompt"].click()
        XCTAssertTrue(waitForClipboardText().contains("- Dropped pin 1"))
        let report = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: Self.saveFolder, includingPropertiesForKeys: nil).first)
        XCTAssertTrue(FileManager.default.fileExists(atPath: report.appendingPathComponent("prompt.md").path))
    }

    /// A point of the screen, from its top-left corner, for the pointer.
    private func globalPoint(_ point: CGPoint) -> XCUICoordinate {
        let anchor = app.statusItems.firstMatch
        return anchor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x - anchor.frame.minX, dy: point.y - anchor.frame.minY))
    }

    /// Opens the picker and takes the whole screen with Return, which shows the bar.
    private func openBar() {
        let before = app.windows.count + app.dialogs.count
        run("record-screen")
        XCTAssertTrue(eventually { self.app.windows.count + self.app.dialogs.count > before }, "the picker should open")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.buttons["Window"].waitForExistence(timeout: 5), "the bar should open")
    }
}
