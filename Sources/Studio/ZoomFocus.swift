//
//  ZoomFocus.swift
//
//  What a zoom looks at: the names of its focus modes, and switching one.
//

import SwiftUI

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
