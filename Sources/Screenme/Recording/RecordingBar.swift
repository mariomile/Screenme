import AppKit
import SwiftUI

/// The one recording bar: it opens as the setup and turns into the controls when the recording starts, in the same
/// window and where the user left it. The glass is the window's; only what is on it changes.
@MainActor
final class RecordingBar {
    private let panel: FloatingPanel
    private let model: Model

    /// Shows the bar with `content` near `area`. `takesKeyboard`: Return and Esc go to it, as during the setup.
    init<Content: View>(_ content: Content, near area: CGRect, on screen: NSScreen, takesKeyboard: Bool = false) {
        model = Model(content: AnyView(content))
        let size = NSHostingView(rootView: content.fixedSize()).fittingSize
        panel = FloatingPanel(frame: Placement.barFrame(size: size, near: area, on: screen), level: .popUpMenu, canBeKey: takesKeyboard)
        let host = NSHostingView(rootView: Surface(model: model) { [weak panel] size in
            guard let panel else { return }
            Self.fit(panel, to: size)
        })
        // The window follows the content through `fit`, so it can glide from one size to the next.
        host.sizingOptions = []
        panel.contentView = host
        panel.present(makeKey: takesKeyboard)
    }

    /// Where the bar is now; the user may have dragged it.
    var frame: CGRect { panel.frame }

    /// The setup is over: the bar stays up, dimmed, and leaves the keyboard to the user's app.
    func settle() {
        panel.allowsKey = false
        model.isSettled = true
    }

    /// Swaps what is on the glass; the window glides to the new size around the same center.
    func turn<Content: View>(into content: Content) {
        withAnimation(.panelIfAllowed) {
            model.content = AnyView(content)
            model.version += 1
            model.isSettled = false
        }
    }

    func close() { panel.dismiss() }

    private static func fit(_ panel: FloatingPanel, to size: CGSize) {
        let old = panel.frame
        guard abs(old.width - size.width) > 0.5 || abs(old.height - size.height) > 0.5 else { return }
        var frame = CGRect(x: (old.midX - size.width / 2).rounded(), y: old.minY, width: size.width, height: size.height)
        if let area = panel.screen?.visibleFrame {
            frame.origin.x = min(max(frame.minX, area.minX + 8), area.maxX - size.width - 8)
        }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return panel.setFrame(frame, display: true) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Animation.panelDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(frame, display: true)
        } completionHandler: {
            MainActor.assumeIsolated { panel.invalidateShadow() }
        }
    }

    private final class Model: ObservableObject {
        @Published var content: AnyView
        /// Counts the contents, so the outgoing one no longer sizes the window.
        @Published var version = 0
        @Published var isSettled = false

        init(content: AnyView) { self.content = content }
    }

    private struct Surface: View {
        @ObservedObject var model: Model
        let sizeChanged: (CGSize) -> Void

        var body: some View {
            let version = model.version
            ZStack {
                model.content
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { if version == model.version { sizeChanged($0) } }
                    .id(version)
                    .transition(.opacity)
            }
            .disabled(model.isSettled)
            .opacity(model.isSettled ? 0.5 : 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: Radius.hud, style: .continuous))
            .glassHUD(radius: Radius.hud)
            .contentShape(RoundedRectangle(cornerRadius: Radius.hud, style: .continuous))
            // The hosting view never hands a drag to `isMovableByWindowBackground`: the bar moves from anywhere but its buttons.
            .gesture(WindowDragGesture())
        }
    }
}
