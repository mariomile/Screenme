import AppKit
import SwiftUI

// MARK: - Recording control bar

/// Elapsed recording time that does not count paused time.
@MainActor
final class RecordingClock: ObservableObject {
    @Published private(set) var isPaused = false
    private var accumulated: TimeInterval = 0
    private var runningSince: Date? = Date()

    func elapsed(at date: Date = Date()) -> TimeInterval {
        accumulated + (runningSince.map { date.timeIntervalSince($0) } ?? 0)
    }

    func pause() {
        guard !isPaused else { return }
        accumulated = elapsed()
        runningSince = nil
        isPaused = true
    }

    func resume() {
        guard isPaused else { return }
        runningSince = Date()
        isPaused = false
    }

    func reset() {
        accumulated = 0
        runningSince = Date()
        isPaused = false
    }
}

/// The recording bar while it records: time, pause, stop, draw, restart and discard. In a recording for an agent also
/// the element tool and small pictures of what was pointed at.
struct RecordingControls: View {
    @ObservedObject var clock: RecordingClock
    @ObservedObject var drawing: LiveDrawing
    /// Nil in an ordinary recording.
    let pointed: PointedShots?
    let togglePause: () -> Void
    let stop: () -> Void
    let toggleDraw: () -> Void
    let togglePointing: () -> Void
    let restart: () -> Void
    let discard: () -> Void

    private var isPointing: Bool { drawing.isOn && drawing.tool == .element }
    private var isDrawing: Bool { drawing.isOn && !(pointed != nil && isPointing) }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: stop) {
                ZStack {
                    Circle().fill(Palette.record)
                    RoundedRectangle(cornerRadius: 2.5).fill(.white).frame(width: 10, height: 10)
                }
                .frame(width: 34, height: 34)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(title: "Stop", pointed == nil ? "Ends the recording and opens it in Quick Access." : "Ends the recording and turns it into tasks for your agent.")

            TimelineView(.periodic(from: .now, by: 0.1)) { context in
                Text(Duration.format(clock.elapsed(at: context.date), tenths: true))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Palette.label)
                    .frame(minWidth: 52, alignment: .leading)
            }
            .padding(.horizontal, 6)

            PulseDot(paused: clock.isPaused)
                .padding(.trailing, 6)

            SymbolButton(clock.isPaused ? "Resume" : "Pause", symbol: clock.isPaused ? "play.fill" : "pause.fill",
                         help: clock.isPaused ? "Continues the same recording." : "Stops recording for a moment; the paused time is left out of the video.",
                         style: .bar(), action: togglePause)
            if pointed != nil {
                SymbolButton(isPointing ? "Stop Pointing  Esc" : LiveDrawTool.element.title, symbol: LiveDrawTool.element.symbol,
                             help: isPointing ? "Clicks go to your apps again." : LiveDrawTool.element.help,
                             style: .bar(active: isPointing), action: togglePointing)
                    .disabled(clock.isPaused)
            }
            SymbolButton(isDrawing ? "Stop Drawing  ⌥⌘D or Esc" : "Draw  ⌥⌘D", symbol: "pencil.tip.crop.circle",
                         help: isDrawing ? "Clicks go to your apps again."
                                            : "Draw on the screen to point things out: pen, arrow, rectangle or highlighter. The drawings are part of the video.",
                         style: .bar(active: isDrawing), action: toggleDraw)
                .disabled(clock.isPaused)
            if let pointed { PointedStrip(pointed: pointed) }
            SymbolButton("Restart", symbol: "arrow.counterclockwise",
                         help: "Throws away what you recorded so far and starts again, without a countdown.", style: .bar(), action: restart)
            SymbolButton("Discard", symbol: "trash", help: "Stops and deletes the recording.", style: .bar(), action: discard)
        }
        .padding(Space.m)
    }
}

private struct PulseDot: View {
    let paused: Bool
    @State private var on = false

    var body: some View {
        Circle()
            .fill(paused ? Palette.warning : Palette.record)
            .frame(width: 8, height: 8)
            .opacity(paused ? 1 : (on ? 1 : 0.3))
            .animation(paused ? .default : .easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: on)
            .onAppear { on = true }
    }
}
