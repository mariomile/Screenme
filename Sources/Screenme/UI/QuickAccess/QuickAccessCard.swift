import AppKit
import QuartzCore
import SwiftUI

/// One Quick Access card: a non-activating panel, so it never takes focus from the app the user is in.
/// It springs to where `QuickAccess` places it on a display-synced link, follows swipes, closes itself
/// after the auto-close delay, and runs the capture actions its views ask for.
@MainActor
final class QuickAccessCard: NSObject {
    let model: CardModel
    let panel: FloatingPanel
    let size: CGSize
    /// The display the card is on; `QuickAccess` renews it when displays change.
    var screen: NSScreen
    private unowned let owner: QuickAccess

    /// Where the card settles in the stack.
    private(set) var rest: CGPoint = .zero
    /// -1 when the card sits at the left edge, 1 at the right edge.
    private(set) var edgeSign: CGFloat = -1

    enum Phase {
        /// In the stack, or springing to its place there.
        case resting
        /// A swipe owns the position.
        case held
        /// The stack is tucked into its handle: the card waits past the screen edge, off screen.
        case tucked
        /// Sliding out for good.
        case leaving
    }
    private(set) var phase = Phase.resting

    // Spring state: panel origin, velocity and the point it moves to.
    private var origin: CGPoint = .zero
    private var velocity: CGPoint = .zero
    private var target: CGPoint = .zero
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0

    private var autoClose: DispatchWorkItem?

    /// `preview`: the picture of `file` while it is still being written (see `QuickAccess.show(_:preview:file:)`).
    init(item: CaptureItem, screen: NSScreen, owner: QuickAccess, preview: CGImage?, file: Task<URL, Error>) {
        self.screen = screen
        self.owner = owner
        let width = Prefs[Pref.quickAccessSize].cardWidth
        let aspect = preview.map { CGFloat($0.height) / CGFloat(max($0.width, 1)) } ?? Thumbnails.aspectRatio(of: item)
        // Between 140 and 220 points tall at the medium width, in proportion for the other sizes.
        let height = CGFloat.minimum(width * 220 / 224, CGFloat.maximum(width * 140 / 224, width * aspect))
        size = CGSize(width: width, height: height)
        model = CardModel(item: item, preview: preview, file: file)

        let inset = QuickAccess.inset
        let frame = CGRect(x: 0, y: 0, width: width + inset * 2, height: height + inset * 2)
        panel = FloatingPanel(frame: frame, level: .statusBar, hasShadow: false,
                              collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary])
        super.init()

        let root = CardRootView(frame: frame)
        root.card = self
        let hosting = FirstMouseHostingView(rootView: QuickAccessCardView(model: model, size: size, card: self))
        hosting.frame = frame
        hosting.autoresizingMask = [.width, .height]
        root.addSubview(hosting)
        panel.contentView = root
        // The thumbnail of the written file, with its watermark and notch cover, replaces the preview.
        whenWritten { [model] in await model.reload() }
    }

    // MARK: Placement

    /// Sets where the card rests. It springs there unless a swipe holds it.
    func place(at rest: CGPoint, edgeSign: CGFloat) {
        self.rest = rest
        self.edgeSign = edgeSign
        guard phase != .held else { return }
        move(to: phase == .tucked ? hiddenPlace : rest)
    }

    private var hiddenPlace: CGPoint { CGPoint(x: rest.x + edgeSign * size.width * 1.2, y: rest.y) }

    /// The card goes past the edge with its stack, or comes back: the next `place` slides it there.
    func setTucked(_ tucked: Bool) {
        guard phase != .leaving, (phase == .tucked) != tucked else { return }
        phase = tucked ? .tucked : .resting
        // A window that leaves the screen under the pointer never hears it left.
        if tucked { model.hovering = false }
        if !tucked { panel.orderFrontRegardless() }
        if tucked { cancelAutoClose() } else { scheduleAutoClose() }
    }

    /// Shows the card just past the screen edge and springs it in.
    func slideIn() {
        origin = CGPoint(x: rest.x + edgeSign * size.width * 0.9, y: rest.y)
        panel.alphaValue = 0
        panel.setFrameOrigin(origin)
        panel.orderFrontRegardless()
        move(to: rest)
        scheduleAutoClose()
    }

    /// Springs the card out past the screen edge; it removes itself once faded.
    func slideOut(velocity: CGFloat) {
        phase = .leaving
        cancelAutoClose()
        self.velocity = CGPoint(x: velocity, y: 0)
        move(to: CGPoint(x: hiddenPlace.x, y: origin.y))
    }

    /// Takes the card off screen now.
    func close() {
        cancelAutoClose()
        stopMotion()
        panel.orderOut(nil)
    }

    // MARK: Actions from the views

    /// Runs `action` on the capture. The card goes away once it did something, except Show in Finder,
    /// and Share, whose menu opens from the card.
    func perform(_ action: CaptureAction) {
        whenWritten { [self] in
            guard await action.perform(model.item), action != .reveal, action != .share else { return }
            owner.dismiss(self)
        }
    }

    /// Runs `work` once the capture's file is written. When writing failed it never runs and the card goes without a
    /// word: `CaptureCoordinator` reports the error, once.
    private func whenWritten(_ work: @escaping @MainActor () async -> Void) {
        Task {
            guard await model.whenWritten(work) != nil else { return }
            owner.dismiss(self)
        }
    }

    func dismiss() {
        owner.dismiss(self)
    }

    func hoverChanged(_ hovering: Bool) {
        model.hovering = hovering
        if hovering { cancelAutoClose() } else { scheduleAutoClose() }
    }

    /// A swipe in progress, `dx` points from where it started. Toward the edge follows the finger, away from it resists.
    func swipeChanged(_ dx: CGFloat) {
        guard phase == .resting || phase == .held else { return }
        phase = .held
        cancelAutoClose()
        stopMotion()
        let toward = dx * edgeSign
        let shown = toward > 0 ? toward : toward * 0.2
        origin.x = rest.x + shown * edgeSign
        velocity = .zero
        panel.setFrameOrigin(origin)
        updateAlpha()
    }

    /// A far or fast swipe toward the edge dismisses; anything else springs back.
    func swipeEnded(_ dx: CGFloat, velocityX: CGFloat) {
        guard phase == .held else { return }
        if dx * edgeSign > 70 || velocityX * edgeSign > 700 {
            owner.dismiss(self, velocity: velocityX)
        } else {
            phase = .resting
            velocity = CGPoint(x: velocityX, y: 0)
            move(to: rest)
            scheduleAutoClose()
        }
    }

    func dragStarted() {
        model.dragging = true
        cancelAutoClose()
    }

    func dragEnded(dropped: Bool) {
        model.dragging = false
        if dropped && Prefs[Pref.quickAccessCloseAfterDrag] {
            owner.dismiss(self)
        } else {
            scheduleAutoClose()
        }
    }

    // MARK: Spring

    private func move(to point: CGPoint) {
        target = point
        guard link == nil else { return }
        lastTick = CACurrentMediaTime()
        // The screen's link, not the view's: that one stops for a window past the edge, and a tucked card would stay there.
        let link = screen.displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stopMotion() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(now - lastTick, 1.0 / 30.0))
        lastTick = now
        step(dt)
        if phase == .leaving && panel.alphaValue < 0.02 {
            owner.remove(self)
        } else if origin == target && velocity == .zero {
            stopMotion()
            if phase == .tucked { panel.orderOut(nil) }
        }
    }

    private func step(_ dt: CGFloat) {
        let stiffness: CGFloat = 280
        let damping: CGFloat = phase == .leaving ? 34 : 25
        for axis in 0..<2 {
            let position = axis == 0 ? origin.x : origin.y
            let goal = axis == 0 ? target.x : target.y
            var v = axis == 0 ? velocity.x : velocity.y
            let acceleration = stiffness * (goal - position) - damping * v
            v += acceleration * dt
            var next = position + v * dt
            if abs(goal - next) < 0.3 && abs(v) < 8 {
                next = goal
                v = 0
            }
            if axis == 0 { origin.x = next; velocity.x = v } else { origin.y = next; velocity.y = v }
        }
        panel.setFrameOrigin(origin)
        updateAlpha()
    }

    private func updateAlpha() {
        let travel = abs(origin.x - rest.x) / (size.width * 0.9)
        panel.alphaValue = max(0, min(1, 1 - travel))
    }

    // MARK: Auto close

    private func scheduleAutoClose() {
        cancelAutoClose()
        let seconds = Prefs[Pref.quickAccessAutoClose]
        guard seconds > 0, !model.hovering, !model.dragging, phase == .resting else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.model.hovering, !self.model.dragging else { return }
                self.whenWritten {
                    // Not a second copy of a capture already saved after capture.
                    if Prefs[Pref.quickAccessAutoCloseSaves] {
                        let item = self.model.item.named
                        _ = Storage.savedCopy(of: item) ?? (try? Storage.save(item))
                    }
                    self.owner.dismiss(self)
                }
            }
        }
        autoClose = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(seconds), execute: work)
    }

    private func cancelAutoClose() {
        autoClose?.cancel()
        autoClose = nil
    }
}
