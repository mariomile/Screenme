import AppKit

/// The shapes the pointer took during a recording (arrow, hand, text cursor), for the video editor, which draws the
/// pointer itself. `time` is the recorder's clock: nil while paused.
@MainActor
final class CursorShapes {
    struct Record {
        var artwork: [PointerArtwork] = []
        /// When the pointer took a shape, by its index in `artwork`.
        var changes: [(time: Double, shape: Int)] = []
    }

    private(set) var record = Record()
    private var timer: Timer?
    private var last: NSCursor?
    private let time: @Sendable () -> Double?

    init(time: @escaping @Sendable () -> Double?) {
        self.time = time
    }

    func start() {
        look()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func look() {
        // The only public way to another app's cursor. It can be nil for a moment: the shape before it stays.
        guard let now = time(), let cursor = NSCursor.currentSystem ?? (record.artwork.isEmpty ? .arrow : nil),
              cursor !== last,
              let picture = PointerArtworkCapture.capture(cursor, id: "artwork-\(record.artwork.count + 1)") else { return }
        last = cursor
        let shape = record.artwork.firstIndex {
            $0.imageData == picture.imageData && $0.anchorPoint == picture.anchorPoint && $0.referenceSize == picture.referenceSize
        } ?? record.artwork.count
        if shape == record.artwork.count { record.artwork.append(picture) }
        if record.changes.last?.shape != shape { record.changes.append((now, shape)) }
    }
}

extension PointerCaptureFile {
    /// What the video editor needs of `events`: the pointer's path, its buttons and the shortcuts, as fractions of the
    /// recorded area.
    init(_ events: RecordingEvents, shapes: CursorShapes.Record = CursorShapes.Record()) {
        self.init()
        artwork = shapes.artwork
        let track = events.cursor ?? CursorTrack(hidden: false)
        var change = 0, sample = 0
        /// The pointer's shape and place at `time`. Only asked forward in time.
        func pointer(at time: Double) -> (shape: String?, x: Double, y: Double) {
            while change + 1 < shapes.changes.count, shapes.changes[change + 1].time <= time { change += 1 }
            while sample + 1 < track.t.count, track.t[sample + 1] <= time { sample += 1 }
            return (shapes.changes.isEmpty ? nil : artwork[shapes.changes[change].shape].artworkID,
                    track.x[sample] / events.width, track.y[sample] / events.height)
        }
        var buttons = (track.down.map { ($0, PointerPressEvent.PressPhase.down) } + track.up.map { ($0, .up) }).sorted { $0.0 < $1.0 }[...]
        var held = false
        func press(until time: Double) {
            while !track.isEmpty, let (when, phase) = buttons.first, when <= time {
                buttons.removeFirst()
                held = phase == .down
                let at = pointer(at: when)
                presses.append(PointerPressEvent(time: when, x: at.x, y: at.y, button: 0, phase: phase, artworkID: at.shape))
            }
        }
        for time in track.t {
            press(until: time)
            let at = pointer(at: time)
            travel.append(PointerTravelSample(time: time, x: at.x, y: at.y, kind: held ? .drag : .move, artworkID: at.shape))
        }
        press(until: .infinity)
        for event in events.events {
            switch event.action {
            case .click(let point, .right, _):
                // The release is not recorded; the editor only shows the press.
                for (time, phase) in [(event.time, PointerPressEvent.PressPhase.down), (event.time + 0.1, .up)] {
                    presses.append(PointerPressEvent(time: time, x: point.x / events.width, y: point.y / events.height,
                                                     button: 1, phase: phase))
                }
            case .shortcut(let keys):
                let modifiers = keys.prefix { "⌃⌥⇧⌘".contains($0) }
                keystrokes.append(RecordingKeystrokeEvent(time: event.time, modifiers: modifiers.map(String.init),
                                                          key: String(keys.dropFirst(modifiers.count))))
            default:
                break
            }
        }
        presses.sort { $0.time < $1.time }
    }
}
