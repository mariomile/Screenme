//
//  StudioCameraLine.swift
//  Screendrop
//
//  The camera line: one line above the film that runs flat while the whole
//  screen shows and climbs where the video zooms in. A hill is a zoom. Pull
//  it up for a closer look, slide it to move it, drag a foot to change when
//  it starts or ends. A click on the flat puts a new one there.
//
//  The line is drawn from the zooms themselves rather than the planned
//  camera move, so it stays under the pointer while one is dragged; the
//  plan catches up when the drag rests.
//

import SwiftUI

enum StudioCameraLineMetrics {
    static let height: CGFloat = 48
    /// Where the line lies while the whole screen shows: along the film's
    /// top edge, so a zoom rises straight out of the footage it's over.
    static let baseline: CGFloat = height - 2
    /// The line at the deepest zoom.
    static let ceiling: CGFloat = 11
    /// What dragging a hill reaches, as the zoom slider does.
    static let zoomRange: ClosedRange<Double> = 1.1...3
    static let knobHeight: CGFloat = 17

    /// The line's height at a zoom level.
    static func y(forZoom zoom: Double) -> CGFloat {
        let clamped = min(max(zoom.isFinite ? zoom : 1, 1), zoomRange.upperBound)
        let share = pow((clamped - 1) / (zoomRange.upperBound - 1), curve)
        return baseline - CGFloat(share) * (baseline - ceiling)
    }

    /// The zoom level a height stands for: the way back from `y(forZoom:)`.
    static func zoom(forY y: CGFloat) -> Double {
        let share = min(max(Double((baseline - y) / (baseline - ceiling)), 0), 1)
        return 1 + pow(share, 1 / curve) * (zoomRange.upperBound - 1)
    }

    /// Most zooms are between 1.2× and 2×. Bending the scale gives those the
    /// larger share of the height, so an ordinary one is a hill, not a bump.
    private static let curve = 0.6
}

extension ZoomAnchorMode {
    var focusTitle: String {
        switch self {
        case .pointerAnchor: "Pointer"
        case .smartAnchor: "Smart"
        case .pinnedAnchor: "Fixed"
        }
    }
}

extension RecordingStudioModel {
    /// Changes what a zoom looks at. One set to a fixed point starts from
    /// where the pointer is.
    func focus(_ cue: inout ZoomCue, on mode: ZoomAnchorMode) {
        cue.anchorMode = mode
        if mode == .pinnedAnchor, let pointer = pointerLocation(at: currentTime) {
            cue.pinnedPoint = pointer
        }
    }
}
