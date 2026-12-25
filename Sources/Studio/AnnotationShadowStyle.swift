//
//  AnnotationShadowStyle.swift
//  Screendrop
//
//  Created by Codex on 02/08/26.
//

import CoreGraphics
import Foundation
import SwiftUI

/// The shape of the card shadow, ported from Framekit. Each style rescales the
/// same base drop: how far it spreads, how far it falls, and how dark it lands.
enum AnnotationShadowStyle: String, CaseIterable, Identifiable, Codable {
    case soft
    case long
    case glow
    case crisp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .soft: "Soft"
        case .long: "Long"
        case .glow: "Glow"
        case .crisp: "Crisp"
        }
    }

    var radiusScale: CGFloat {
        switch self {
        case .soft: 1
        case .long: 1.2
        case .glow: 1.6
        case .crisp: 0.8
        }
    }

    var yOffsetScale: CGFloat {
        switch self {
        case .soft: 0.3
        case .long: 0.9
        case .glow: 0
        case .crisp: 0.2
        }
    }

    var opacityScale: CGFloat {
        switch self {
        case .soft: 1
        case .long: 0.85
        case .glow: 0.7
        case .crisp: 1.1
        }
    }

    /// The slider mostly grows the drop rather than darkening it: opacity
    /// reaches its ceiling early and stays there, which is what keeps a large
    /// shadow from turning into a black smear.
    func layer(strength: CGFloat, referenceEdge: CGFloat) -> AnnotationShadowLayer? {
        let strength = min(max(strength, 0), 1)
        guard strength > 0, referenceEdge > 0 else { return nil }

        let radius = referenceEdge * 0.17 * strength * radiusScale
        let alpha = min(0.5, min(0.35, 0.08 + strength * 1.35) * opacityScale)
        return AnnotationShadowLayer(
            yOffset: radius * yOffsetScale,
            radius: radius,
            alpha: alpha
        )
    }
}

/// A resolved card shadow.
struct AnnotationShadowLayer {
    /// Downward drop, in the same units as `radius`.
    var yOffset: CGFloat
    /// SwiftUI blur radius. Core Graphics wants roughly twice this.
    var radius: CGFloat
    var alpha: CGFloat

    var coreGraphicsBlur: CGFloat { radius * 2 }
}
