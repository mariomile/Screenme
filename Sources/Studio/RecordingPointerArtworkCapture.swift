//
//  RecordingPointerArtworkCapture.swift
//  Screendrop
//
//  Converts AppKit-provided cursor images into the recording sidecar format.
//  The sidecar always keeps what macOS showed; PointerShape stand-ins are
//  swapped in only when the Studio draws it.
//

import AppKit
import Foundation

extension PointerArtworkCapture {
    /// The cursors that show whenever macOS shows them: the arrow and the
    /// pointing hand. Every other shape is held back until it's used (see
    /// `PointerTimeline.build`).
    static var steadyCursorImages: Set<Data> {
        Set([SystemPointer.arrow, SystemPointer.pointingHand].compactMap { $0 })
    }
}

extension PointerArtwork {
    /// What the Studio draws for this captured cursor: a circle for every
    /// cursor, or the chosen arrow in place of the macOS arrow and the vector
    /// hand for any pointing hand. Only the arrow leans as it moves.
    /// `inverted` turns a vector arrow, and the hand beside it, black inside
    /// a white outline; the macOS arrow stays as macOS drew it.
    @MainActor
    func styled(_ style: RecordingCursorStyle, inverted: Bool) -> PointerArtwork {
        if let shape = style.shape, shape.isCircle {
            return shape.artwork ?? self
        }
        let inverts = inverted && style.shape != nil
        if imageData == SystemPointer.arrow {
            var arrow = style.shape?.artwork(inverted: inverts) ?? self
            arrow.leans = true
            return arrow
        }
        if imageData == SystemPointer.pointingHand || isBrowserHand {
            return PointerShape.hand.artwork(inverted: inverts) ?? self
        }
        return self
    }
}

extension PointerArtwork {
    /// Whether this is the macOS pointing hand, or a browser's own link hand.
    @MainActor
    var isPointingHand: Bool {
        imageData == SystemPointer.pointingHand || isBrowserHand
    }
}

@MainActor
private enum SystemPointer {
    static let arrow = PointerArtworkCapture.capture(NSCursor.arrow, id: "")?.imageData
    static let pointingHand = PointerArtworkCapture.capture(NSCursor.pointingHand, id: "")?.imageData
}

extension PointerArtwork {
    /// Browsers draw their own link hand, a pixel to the right of the macOS
    /// one. Its 32-point square and fingertip hot spot are distinct from
    /// every other system cursor (the open hand grabs at its center).
    nonisolated var isBrowserHand: Bool {
        referenceSize == PointerArtwork.Size(width: 32, height: 32)
            && anchorPoint == PointerArtwork.Point(x: 13, y: 8)
    }
}
