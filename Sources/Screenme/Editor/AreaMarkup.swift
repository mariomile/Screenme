import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Drawing on an area capture where it was taken: the picture stays at its place on screen, everything else is
/// dimmed, and the editor's tools sit in a bar under it. One run per capture.
@MainActor
final class AreaMarkup: NSObject, EditorHost {
    enum Outcome {
        /// The capture holds the drawings. `copied`: Copy for AI already filled the clipboard.
        case done(copied: Bool)
        /// The user closed it: the capture and its drawings stay in the Library, nothing else happens.
        case closed
        /// The user wants the editor window, on this same document.
        case edit(EditorController)
    }

    /// Room around the picture for the handles of what is drawn at its edges.
    private static let margin: CGFloat = 32

    let window: NSWindow
    private let controller: EditorController
    private var events: OverlayEventTap?
    private var continuation: CheckedContinuation<Outcome, Never>?

    /// Shows `picture`, taken from `area` (global Cocoa coordinates) on `screen`, until the user is done with it.
    /// `file` is the capture still being written. Focus goes back to the app that had it.
    static func run(_ item: CaptureItem, picture: CGImage, scale: CGFloat, area: CGRect, screen: NSScreen,
                    file: Task<URL, Error>) async -> Outcome {
        let controller = EditorController(item: item, source: ImageSource(image: picture, unit: scale), file: file)
        let previous = FocusKeeper.frontmostExternal()
        let outcome = await AreaMarkup(controller: controller, area: area, screen: screen).outcome()
        if case .edit = outcome {
            // The editor makes Screenme a regular app. Done while Screenme is already the active one, its window
            // left the screen a moment after opening.
            await FocusKeeper.restore(previous)
        } else {
            Task { await FocusKeeper.restore(previous) }
        }
        return outcome
    }

    init(controller: EditorController, area: CGRect, screen: NSScreen) {
        self.controller = controller
        // Over the menu bar and the Dock, which an area can include.
        let panel = OverlayPanel(screen: screen, level: .statusBar)
        window = panel
        super.init()
        controller.host = self

        let place = area.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        let content = DimmedView(frame: CGRect(origin: .zero, size: screen.frame.size))
        let canvas = CanvasView(controller: controller, pinned: CGPoint(x: Self.margin, y: Self.margin))
        canvas.frame = place.insetBy(dx: -Self.margin, dy: -Self.margin)
        content.addSubview(canvas)

        let bar = NSHostingView(rootView: AreaToolbar(c: controller, edit: { [weak self] in self?.openEditor() },
                                                      close: { [weak self] in self?.close() }))
        bar.frame = Placement.barFrame(size: bar.fittingSize, near: area, on: screen)
            .offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        content.addSubview(bar)
        panel.contentView = content

        let tools = ToolChoice.visible.filter { if case .draw = $0 { true } else { false } }
        let last = ToolChoice.draw(Prefs[Pref.editorLastTool])
        controller.choose(tools.contains(last) ? last : tools.first ?? .select)
    }

    /// Tests keep it off the user's screen with `visible: false`.
    func outcome(visible: Bool = true) async -> Outcome {
        FocusKeeper.allowBackgroundCursor()
        events = OverlayEventTap([.keyDown], handle: { [weak self] in self?.handle($0) ?? false },
                                 pointerMoved: {}, screensChanged: { [weak self] in self?.closeIfScreenChanged() })
        if visible {
            FocusKeeper.activateSelf()
            window.makeKeyAndOrderFront(nil)
        }
        // The system color panel would open under this one. It goes back to its own level each time it shows,
        // so it is raised after that.
        let colors = NSColorPanel.shared
        let colorLevel = colors.level
        let raised = NSWindow.Level(window.level.rawValue + 1)
        let raising = colors.observe(\.isVisible) { panel, _ in
            DispatchQueue.main.async { if panel.isVisible { panel.level = raised } }
        }

        let outcome = await withCheckedContinuation { continuation = $0 }
        events?.stop()
        raising.invalidate()
        colors.orderOut(nil)
        colors.level = colorLevel
        window.orderOut(nil)
        return outcome
    }

    private func end(_ outcome: Outcome) {
        continuation?.resume(returning: outcome)
        continuation = nil
    }

    /// Returns true when the event was used.
    private func handle(_ event: NSEvent) -> Bool {
        guard event.window === window, let action = ownCommand(for: event) ?? controller.command(for: event) else { return false }
        action()
        return true
    }

    /// The keys that mean something else here than in the editor window. A text being typed keeps its own.
    private func ownCommand(for event: NSEvent) -> (() -> Void)? {
        guard !(window.firstResponder is NSText) else { return nil }
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        // ⌘C copies the picture even with the last arrow still selected: pasting it is why the user is here.
        if mods == .command, event.charactersIgnoringModifiers?.lowercased() == "c" { return controller.save }
        // The canvas uses Esc to cancel a crop or clear the selection first.
        if Int(event.keyCode) == kVK_Escape, controller.mode.crop == nil, controller.selection.isEmpty { return close }
        return nil
    }

    private func openEditor() {
        controller.canvas?.finishTextEditing()
        end(.edit(controller))
    }

    /// The same notification comes when only the Dock changes, which leaves the picture in its place.
    private func closeIfScreenChanged() {
        if !NSScreen.screens.contains(where: { $0.frame == window.frame }) { close() }
    }

    // MARK: EditorHost

    var copyFinishes: Bool { true }

    func finished(copied: Bool) { end(.done(copied: copied)) }

    /// Keeps what was drawn. A failure says so and closes anyway: the capture itself is in the Library.
    func close() {
        Task {
            do {
                try await controller.saveToCapture()
            } catch {
                Feedback.failure("Could not save the drawings: \(error.localizedDescription)", duration: 3.2)
            }
            end(.closed)
        }
    }
}

/// The dimmed screen behind the picture.
private final class DimmedView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.38).setFill()
        dirtyRect.fill()
    }
}

/// The editor's own dock, with the ways out at its ends: leaving on the left, the picture's next stop on the right.
private struct AreaToolbar: View {
    @ObservedObject var c: EditorController
    let edit: () -> Void
    let close: () -> Void

    var body: some View {
        DrawingDock(c: c) {
            ToolTile("Close", help: Tooltip.text("Close (Esc)", "Closes without copying. The capture and what you drew stay in the Library."),
                     action: close) { Image(systemName: "xmark") }
            DockDivider()
        } extra: {
            ToolTile(CaptureAction.copyText.shortTitle(for: .image), help: CaptureAction.copyText.tooltip(for: .image), action: c.copyText) {
                Image(systemName: CaptureAction.copyText.symbol(for: .image))
            }
            ToolTile("Editor", help: Tooltip.text("Open in Editor", "Moves what you drew to the editor window, for its look, resizing and sharing."),
                     action: edit) { Image(systemName: "macwindow") }
            Button { c.save() } label: {
                HStack(spacing: Space.s) {
                    Text("Copy").fontWeight(.semibold)
                    Image(systemName: "return").font(.system(size: 11, weight: .semibold)).opacity(0.75).accessibilityHidden(true)
                }
                .padding(.horizontal, Space.xs)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityLabel("Copy")
            .help(title: "Copy (Return or ⌘C)", "Copies the picture with what you drew and closes.")
        }
        // Fixed: the bar is measured once, so options wider than this scroll instead of widening it past its clickable frame.
        .frame(width: 912)
        // Room for the shadow and the edge of the glass.
        .padding(Space.s)
    }
}
