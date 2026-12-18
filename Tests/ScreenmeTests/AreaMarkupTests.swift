import AppKit
import XCTest
@testable import Screenme

/// Drawing on an area capture in place: where the bar goes, and the three ways out over a file that may still be
/// on its way to disk.
@MainActor
final class AreaMarkupTests: PrefsSandboxTestCase {
    private struct DiskFull: Error {}

    private func picture() throws -> CGImage {
        try XCTUnwrap(CGImage.drawn(width: 400, height: 240, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) { context in
            context.setFillColor(.white)
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 240))
        })
    }

    /// The drawing, not on screen, over a capture that takes `delay` to reach the disk.
    private func markup(delay: Duration = .zero, failing: Bool = false) throws -> (AreaMarkup, EditorController, URL) {
        let url = try temporaryFolder().appendingPathComponent("Shot.png")
        let image = try picture()
        let file = Task<URL, Error> {
            try await Task.sleep(for: delay)
            if failing { throw DiskFull() }
            try Storage.write(image, to: url, scale: 2)
            return url
        }
        let controller = EditorController(item: CaptureItem(url: url, kind: .image), source: ImageSource(image: image, unit: 2), file: file)
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let area = CGRect(x: screen.frame.midX - 100, y: screen.frame.midY - 60, width: 200, height: 120)
        return (AreaMarkup(controller: controller, area: area, screen: screen), controller, url)
    }

    /// Runs `markup` up to where it waits for the user.
    private func started(_ markup: AreaMarkup) async -> Task<AreaMarkup.Outcome, Never> {
        let outcome = Task { await markup.outcome(visible: false) }
        await Task.yield()
        return outcome
    }

    private func drawBox(_ controller: EditorController) {
        controller.perform { state in
            var box = Annotation(kind: .rectangle, style: ToolKind.rectangle.traits.style, at: CGPoint(x: 40, y: 40))
            box.shape = .box(CGRect(x: 40, y: 40, width: 200, height: 100))
            state.annotations.append(box)
        }
    }

    func testTheBarGoesUnderTheAreaThenAboveThenInside() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let visible = screen.visibleFrame
        let size = CGSize(width: 680, height: 97)
        let middle = CGRect(x: visible.midX - 200, y: visible.midY - 100, width: 400, height: 200)
        XCTAssertEqual(Placement.barFrame(size: size, near: middle, on: screen).maxY, middle.minY - 14)

        let low = CGRect(x: visible.midX - 200, y: visible.minY, width: 400, height: 200)
        XCTAssertEqual(Placement.barFrame(size: size, near: low, on: screen).minY, low.maxY + 14)

        let tall = Placement.barFrame(size: size, near: screen.frame, on: screen)
        XCTAssertTrue(visible.contains(tall))
        XCTAssertLessThan(tall.minY, visible.minY + 60, "inside the bottom edge")

        let corner = CGRect(x: visible.minX, y: visible.midY, width: 30, height: 30)
        XCTAssertTrue(visible.contains(Placement.barFrame(size: size, near: corner, on: screen)))
    }

    /// Return pressed at once: the plain picture, written late, must not land over the drawn one.
    func testDoneWaitsForTheFileAndLeavesTheDrawnPictureInIt() async throws {
        let (markup, controller, url) = try markup(delay: .milliseconds(200))
        drawBox(controller)
        let outcome = await started(markup)
        controller.save()
        guard case .done(copied: false) = await outcome.value else { return XCTFail("Done should end it") }

        let plain = try XCTUnwrap(Storage.encoded(try picture(), as: .png, scale: 2))
        XCTAssertNotEqual(try Data(contentsOf: url), plain)
        XCTAssertEqual(try Data(contentsOf: EditSidecar.originalURL(for: url)), plain, "the original is whole")
        XCTAssertEqual(EditSidecar.load(for: url)?.state, controller.state)
    }

    func testDoneWithNothingDrawnLeavesTheFileAsCaptured() async throws {
        let (markup, controller, url) = try markup()
        let outcome = await started(markup)
        controller.save()
        guard case .done = await outcome.value else { return XCTFail("Done should end it") }
        XCTAssertEqual(try Data(contentsOf: url), try XCTUnwrap(Storage.encoded(try picture(), as: .png, scale: 2)))
        XCTAssertNil(EditSidecar.load(for: url))
    }

    func testCloseKeepsTheDrawingsInTheCapture() async throws {
        let (markup, controller, url) = try markup(delay: .milliseconds(50))
        drawBox(controller)
        let outcome = await started(markup)
        markup.close()
        guard case .closed = await outcome.value else { return XCTFail("Close should end it") }
        XCTAssertEqual(EditSidecar.load(for: url)?.state, controller.state)
    }

    /// A capture that cannot be saved never leaves the drawing, and the next capture with it, stuck.
    func testCloseEndsEvenWhenSavingFails() async throws {
        let (markup, controller, _) = try markup(failing: true)
        drawBox(controller)
        let outcome = await started(markup)
        markup.close()
        guard case .closed = await outcome.value else { return XCTFail("Close should end it") }
        XCTAssertTrue(controller.isDirty)
    }
}
