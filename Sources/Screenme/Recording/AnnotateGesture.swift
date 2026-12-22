import Foundation

/// The one shortcut of Annotate for AI, read as taps and holds: a tap starts recording and another stops it,
/// holding it while recording draws where the pointer goes. The press that starts the recording can already be the
/// hold that draws, and never stops it.
struct AnnotateGesture {
    enum Step: Equatable {
        case start
        case penDown
        /// `keep` is false after a tap: the pointer's drift during it is not a drawing.
        case penUp(keep: Bool)
        case stop
    }

    /// A press shorter than this, in seconds, is a tap.
    static let tapLimit: TimeInterval = 0.3

    private(set) var isHeld = false
    private var pressedAt: TimeInterval = 0
    private var startsRecording = false

    mutating func press(at time: TimeInterval, recording: Bool) -> Step {
        isHeld = true
        pressedAt = time
        startsRecording = !recording
        return recording ? .penDown : .start
    }

    mutating func release(at time: TimeInterval) -> [Step] {
        guard isHeld else { return [] }
        isHeld = false
        let tapped = time - pressedAt < Self.tapLimit
        return tapped && !startsRecording ? [.penUp(keep: false), .stop] : [.penUp(keep: !tapped)]
    }
}
