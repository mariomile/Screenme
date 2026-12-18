import AppKit

extension EditorController {
    /// The Cmd shortcuts. A menu bar app has no Edit menu to hold them, so this table stands in for one.
    /// While a text field has focus, the standard edit commands go to it through the responder chain.
    /// Plain keys are not here: the canvas handles them in `keyDown` when it has focus.
    func command(for event: NSEvent) -> (() -> Void)? {
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard mods.contains(.command) else { return nil }
        let shift = mods.contains(.shift), option = mods.contains(.option)
        let typing = event.window?.firstResponder is NSText
        let c = self
        func send(_ action: Selector) -> () -> Void { { NSApp.sendAction(action, to: nil, from: nil) } }

        switch event.charactersIgnoringModifiers?.lowercased() ?? "" {
        case "z": return typing ? send(shift ? Selector(("redo:")) : Selector(("undo:"))) : (shift ? c.redo : c.undo)
        case "x": return typing ? send(#selector(NSText.cut(_:))) : nil
        case "c" where shift && !typing: return c.copyForAI
        case "c": return typing ? send(#selector(NSText.copy(_:))) : { if !c.copySelection() { c.copyImage() } }
        case "v": return typing ? send(#selector(NSText.paste(_:))) : { _ = c.pasteAnnotations() }
        case "a": return typing ? send(#selector(NSText.selectAll(_:))) : c.selectAll
        case "s": return shift ? c.saveAs : c.save
        case "d": return c.duplicateSelection
        case "]": return { c.arrange(option ? .front : .forward) }
        case "[": return { c.arrange(option ? .back : .backward) }
        case "=", "+": return c.zoomIn
        case "-": return c.zoomOut
        case "0": return c.zoomFit
        case "1": return c.zoomActual
        case "w": return { c.host?.close() }
        default: return nil
        }
    }
}
