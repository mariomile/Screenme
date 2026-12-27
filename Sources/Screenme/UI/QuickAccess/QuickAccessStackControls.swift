import AppKit
import SwiftUI

/// The stack's own controls on one screen: above two or more cards, Tuck and Clear All; while the stack is tucked,
/// a handle on the screen edge with the number of cards, which brings them back.
@MainActor
final class QuickAccessStackControls {
    /// The room the controls take above the cards.
    static let height: CGFloat = 38

    private let panel = FloatingPanel(frame: .zero, level: .statusBar, hasShadow: false,
                                      collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary])
    private let tuck: (Bool) -> Void
    private let clear: () -> Void
    /// One host for the panel's life: a press on its own buttons updates it.
    private var host: FirstMouseHostingView<StackControlsView>?

    init(tuck: @escaping (Bool) -> Void, clear: @escaping () -> Void) {
        self.tuck = tuck
        self.clear = clear
    }

    /// `stackTop` is where the next card would start.
    func update(count: Int, tucked: Bool, rightSide: Bool, area: CGRect, stackTop: CGFloat, margin: CGFloat) {
        guard tucked || count > 1 else { return panel.orderOut(nil) }
        let tuck = tuck, clear = clear
        let view = StackControlsView(count: count, tucked: tucked, rightSide: rightSide, tuck: { tuck(!tucked) }, clear: clear)
        let host = host ?? FirstMouseHostingView(rootView: view)
        host.rootView = view
        self.host = host
        if panel.contentView !== host { panel.contentView = host }
        let size = host.fittingSize
        let inset = tucked ? 0 : margin
        let x = rightSide ? area.maxX - inset - size.width : area.minX + inset
        let y = tucked ? area.minY + margin + 60 : min(stackTop, area.maxY - size.height)
        panel.setFrame(CGRect(origin: CGPoint(x: x, y: y), size: size), display: true)
        panel.orderFrontRegardless()
    }

    func close() { panel.orderOut(nil) }
}

private struct StackControlsView: View {
    let count: Int
    let tucked: Bool
    let rightSide: Bool
    let tuck: () -> Void
    let clear: () -> Void

    var body: some View {
        if tucked { handle } else { header }
    }

    private var handle: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: rightSide ? Radius.thumbnail : 0, bottomLeadingRadius: rightSide ? Radius.thumbnail : 0,
                                           bottomTrailingRadius: rightSide ? 0 : Radius.thumbnail, topTrailingRadius: rightSide ? 0 : Radius.thumbnail,
                                           style: .continuous)
        return Button(action: tuck) {
            VStack(spacing: Space.s) {
                Text("\(count)").font(.dsNumeric)
                Image(systemName: rightSide ? "chevron.left" : "chevron.right").font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(Palette.label)
            .frame(width: 24, height: 64)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: shape)
        .help(title: "Show Captures", "Brings the cards back.")
        .accessibilityLabel("Show Captures")
        .accessibilityValue("\(count)")
    }

    private var header: some View {
        GlassEffectContainer(spacing: GlassMetrics.containerSpacing) {
            HStack(spacing: GlassMetrics.gap) {
                GlassIconButton(systemImage: rightSide ? "chevron.right" : "chevron.left", help: "Tuck into the Edge", action: tuck)
                GlassCapsuleButton(title: "Clear All", action: clear)
                    .help("Hides every card. The captures stay in the Library.")
            }
        }
        .padding(Space.xs)
    }
}
