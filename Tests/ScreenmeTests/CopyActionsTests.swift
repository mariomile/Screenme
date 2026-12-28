import XCTest
@testable import Screenme

/// Copy as Markdown and Copy Path: the link text, and finding the copy Save already made.
final class CopyActionsTests: PrefsSandboxTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        folder = try temporaryFolder()
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Saved"), withIntermediateDirectories: true)
        Prefs[Pref.saveDirectory] = folder.appendingPathComponent("Saved").path
    }

    func testMarkdownUsesTheNameWithoutExtensionAndAnEncodedPath() {
        let url = URL(fileURLWithPath: "/Users/me/Desktop/Screenme 2026-10-21 at 10.00.00.png")
        XCTAssertEqual(CaptureAction.markdownImage(for: url),
                       "![Screenme 2026-10-21 at 10.00.00](/Users/me/Desktop/Screenme%202026-10-21%20at%2010.00.00.png)")
    }

    @MainActor func testCopyTextCopiesTheTextInAnImageAndLeavesTheClipboardWhenThereIsNone() async throws {
        func picture(_ text: String) throws -> CGImage {
            try XCTUnwrap(CGImage.drawn(width: 800, height: 200, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) { context in
                context.setFillColor(.white)
                context.fill(CGRect(x: 0, y: 0, width: 800, height: 200))
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                text.draw(at: CGPoint(x: 40, y: 70), withAttributes: [.font: NSFont.systemFont(ofSize: 48), .foregroundColor: NSColor.black])
                NSGraphicsContext.current = nil
            })
        }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let found = await CaptureAction.copyText(in: try picture("Invoice total 42"), to: board)
        XCTAssertTrue(found)
        XCTAssertEqual(board.string(forType: .string), "Invoice total 42")

        let none = await CaptureAction.copyText(in: try picture(""), to: board)
        XCTAssertFalse(none)
        XCTAssertEqual(board.string(forType: .string), "Invoice total 42")
        XCTAssertFalse(CaptureAction.copyText.isAvailable(for: .video))
    }

    func testMarkdownEncodesParenthesesSoTheLinkDoesNotEndEarly() {
        let url = URL(fileURLWithPath: "/tmp/shot (1).gif")
        XCTAssertEqual(CaptureAction.markdownImage(for: url), "![shot (1)](/tmp/shot%20%281%29.gif)")
    }

    @MainActor func testSavedCopyIsFoundUnderItsOwnOrANumberedName() throws {
        let capture = folder.appendingPathComponent("Shot.png")
        try Data("new".utf8).write(to: capture)
        XCTAssertNil(Storage.savedCopy(of: CaptureItem(url: capture, kind: .image)))

        // A different file already holds the name: Save wrote "Shot 2.png".
        try Data("old".utf8).write(to: Storage.saveDirectory.appendingPathComponent("Shot.png"))
        let saved = try Storage.save(CaptureItem(url: capture, kind: .image))
        XCTAssertEqual(saved.lastPathComponent, "Shot 2.png")
        XCTAssertEqual(Storage.savedCopy(of: CaptureItem(url: capture, kind: .image)), saved)
    }

    @MainActor func testAnEditedCaptureNoLongerMatchesItsSavedCopy() throws {
        let capture = folder.appendingPathComponent("Shot.png")
        try Data("before".utf8).write(to: capture)
        try Storage.save(CaptureItem(url: capture, kind: .image))
        try Data("after".utf8).write(to: capture)
        XCTAssertNil(Storage.savedCopy(of: CaptureItem(url: capture, kind: .image)))
    }

    func testCopyImageWritesOneItemWithTheImageAndTheFile() throws {
        let capture = folder.appendingPathComponent("Shot.png")
        try Data("png".utf8).write(to: capture)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        Clipboard.copyImage(at: capture, to: board)

        XCTAssertEqual(board.pasteboardItems?.count, 1)
        let item = try XCTUnwrap(board.pasteboardItems?.first)
        XCTAssertEqual(item.data(forType: .png), Data("png".utf8))
        XCTAssertEqual(item.string(forType: .fileURL), capture.absoluteString)
    }
}
