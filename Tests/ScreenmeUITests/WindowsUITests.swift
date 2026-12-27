import XCTest

/// Screenme's own windows: Library, Settings. Driven by links and keys only.
final class WindowsUITests: ScreenmeUITestCase {
    func testLibraryRenamesFindsAndTrashesACapture() {
        launch()
        // One capture at a time: a link that arrives during a capture is ignored, like a shortcut.
        run("capture-area", area: CGRect(x: 300, y: 300, width: 300, height: 200))
        waitForCaptures(1)
        run("capture-area", area: CGRect(x: 320, y: 320, width: 200, height: 150))
        waitForCaptures(2)
        run("open-history")
        let library = window("Library")
        XCTAssertTrue(library.staticTexts["2 captures"].waitForExistence(timeout: 5))

        // From the keyboard: the grid has the focus and the newest is selected, so Return renames it.
        library.typeKey(.return, modifierFlags: [])
        let name = library.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 3), "Return should edit the name")
        keep(library.screenshot(), "Library rename")
        name.typeKey("a", modifierFlags: .command)
        name.typeText("Checkout draft\r")
        XCTAssertTrue(library.staticTexts["Checkout draft"].waitForExistence(timeout: 3))

        // The keys go back to the grid: Return names it again, Esc leaves it as it was.
        library.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(name.waitForExistence(timeout: 3), "the grid should have the keys after a rename")
        name.typeKey(.escape, modifierFlags: [])

        library.typeKey("f", modifierFlags: .command)
        library.typeText("draft")
        XCTAssertTrue(library.staticTexts["1 capture"].waitForExistence(timeout: 3), "the new name should be found")
        keep(library.screenshot(), "Library search")

        library.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(library.staticTexts["2 captures"].waitForExistence(timeout: 3), "Esc should clear the search")
        library.collectionViews["Captures"].groups.firstMatch.click()
        library.typeKey(.delete, modifierFlags: .command)
        XCTAssertTrue(library.staticTexts["1 capture"].waitForExistence(timeout: 3), "⌘⌫ should trash the selected capture")
    }

    func testSettingsSidebarChangesThePaneFromTheKeyboard() {
        launch()
        run("settings?tab=general")
        let settings = window("Screenme Settings")
        let outline = settings.outlines.firstMatch
        XCTAssertTrue(outline.waitForExistence(timeout: 5))
        let rows = outline.outlineRows
        XCTAssertGreaterThanOrEqual(rows.count, 9)

        // From General, select each tab with the arrow keys and check the pane title follows.
        for title in ["General", "Screenshots", "Quick Access", "Recording"] {
            if title != "General" { settings.typeKey(.downArrow, modifierFlags: []) }
            XCTAssertTrue(settings.staticTexts[title].waitForExistence(timeout: 3), "\(title) pane should show")
        }
    }
}

/// The annotation editor opened after a capture.
final class EditorUITests: ScreenmeUITestCase {
    func testEditorOpensOnThePointersScreenAndCopyCanClose() throws {
        prefs["afterShotOpenEditor"] = "<true/>"
        prefs["editor.closeAfterCopy"] = "<true/>"
        launch()
        run("capture-area", area: CGRect(x: 300, y: 300, width: 400, height: 260))
        let capture = try XCTUnwrap(waitForCaptures(1).first)
        let editor = window(capture.lastPathComponent)

        let pointer = NSEvent.mouseLocation
        let screen = try XCTUnwrap(NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) })
        // XCUI frames are top-left points from the top of the first screen.
        let top = NSScreen.screens[0].frame.maxY
        let center = CGPoint(x: editor.frame.midX, y: top - editor.frame.midY)
        XCTAssertTrue(screen.frame.contains(center), "the editor should open on the screen the pointer is on")

        NSPasteboard.general.clearContents()
        editor.typeKey("c", modifierFlags: .command)
        XCTAssertTrue(eventually { NSPasteboard.general.data(forType: .png) != nil }, "the image should be copied")
        XCTAssertTrue(eventually { !editor.exists }, "the editor should close after copying")
    }
}
