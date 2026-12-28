import AppKit
import SwiftUI
import XCTest
@testable import Screenme

/// The editor window is never so narrow that AppKit hides the right end of the toolbar, where Copy and Done are.
final class EditorToolbarTests: PrefsSandboxTestCase, NSToolbarDelegate {
    private var items: [NSToolbarItem] = []

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace] + items.map(\.itemIdentifier)
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        items.map(\.itemIdentifier) + [.flexibleSpace]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        items.first { $0.itemIdentifier == identifier }
    }

    @MainActor
    func testMinimumWidthShowsTheActionsAndTheTools() throws {
        let image = try XCTUnwrap(CGImage.drawn(width: 40, height: 30, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) { _ in })
        let c = EditorController(item: CaptureItem(url: URL(fileURLWithPath: "/tmp/editor-test.png"), kind: .image),
                                 source: ImageSource(image: image, unit: 1))
        items = [AnnotationEditor.toolbarItem(.init("actions"), EditorActions(c: c))]
        let width = AnnotationEditor.minimumSize.width
        let dock = NSHostingView(rootView: DrawingDock(c: c) { EmptyView() } extra: { ZoomControls(c: c) }).fittingSize.width
        XCTAssertLessThanOrEqual(dock, width - LookCard.width - 3 * Space.xl, "the tools fit beside the look card")

        // Invisible: the test needs AppKit's toolbar layout, not a window on the user's screen.
        let window = NSWindow(contentRect: CGRect(x: 100, y: 100, width: width, height: 600),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        let toolbar = NSToolbar(identifier: "editor-toolbar-test")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = NSWindow.ToolbarStyle.unified
        window.title = "Screenshot 2026-12-27 at 10.30.12.png"
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        window.setContentSize(CGSize(width: width, height: 600))
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        let visible = Set(toolbar.visibleItems?.map(\.itemIdentifier.rawValue) ?? [])
        XCTAssertTrue(visible.contains("actions"), "At \(width) points the toolbar hides Copy and Done")
    }

    /// A tool switched off in Settings has no button in the tools (they show `ToolGroup.visible`), and its letter does nothing.
    @MainActor
    func testAHiddenToolLeavesTheToolbarsAndItsKey() throws {
        XCTAssertEqual(Set(ToolChoice.all), Set([.select, .crop] + ToolKind.allCases.map { .draw($0) }))
        XCTAssertEqual(ToolChoice.visible, ToolChoice.all)
        for tool in [ToolChoice.draw(.blur), .crop] { Prefs[Pref.showsTool(tool)] = false }
        XCTAssertEqual(ToolChoice.visible, ToolChoice.all.filter { $0 != .draw(.blur) && $0 != .crop })
        XCTAssertFalse(ToolGroup.visible.contains(.crop), "a group with no tools left has no button")
        XCTAssertTrue(ToolGroup.visible.contains(.hide), "Pixelate is still there")

        let image = try XCTUnwrap(CGImage.drawn(width: 40, height: 30, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) { _ in })
        let c = EditorController(item: CaptureItem(url: URL(fileURLWithPath: "/tmp/editor-test.png"), kind: .image),
                                 source: ImageSource(image: image, unit: 1))
        let canvas = CanvasView(controller: c)
        func press(_ key: String) throws {
            canvas.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                                context: nil, characters: key, charactersIgnoringModifiers: key,
                                                                isARepeat: false, keyCode: 200)))
        }
        try press("b")
        XCTAssertEqual(c.mode, .select)
        try press("p")
        XCTAssertEqual(c.mode, .draw(.pen))
        XCTAssertEqual(Prefs[Pref.editorLastTool], .pen, "the next area capture starts on it")

        // A button of the toolbar goes back to the tool of its group used last.
        try press("h")
        c.pick(ToolGroup.arrow)
        c.pick(ToolGroup.draw)
        XCTAssertEqual(c.mode, .draw(.highlighter))
    }
}
