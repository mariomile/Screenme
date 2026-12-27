import AppKit
import CoreGraphics
import ImageIO
import SwiftUI

nonisolated enum AnnotationBackgroundRenderer {
    private static let wallpaperCache = BoundedCGImageCache(byteLimit: 64 * 1024 * 1024, countLimit: 4)

    static func beginWallpaperUse() -> BoundedCGImageCache.Lease { wallpaperCache.beginUse() }

    // Preview and export supply their own rounded paths and vertical axis.
    // The inner bezel stays dark as the tint fades. Only the outer lip
    // picks up the wallpaper, with a narrow reflection along its bevel.
    static func drawGlassEdges(
        width: CGFloat, card: CGPath, image: CGPath,
        opacity: CGFloat, top: CGFloat, in context: CGContext
    ) {
        context.saveGState()
        defer { context.restoreGState() }
        context.addPath(card)
        context.clip()

        let size = image.boundingBoxOfPath.size
        let edge = min(width * 0.075, min(size.width, size.height) * 0.003)
        let strength = min(max(opacity, 0), 1)
        let bezel = 1 - pow(1 - strength, 7)
        func stroke(_ path: CGPath, _ lineWidth: CGFloat, _ white: CGFloat, _ alpha: CGFloat) {
            context.setStrokeColor(gray: white, alpha: alpha)
            context.setLineWidth(lineWidth)
            context.addPath(path)
            context.strokePath()
        }

        // Overlapping strokes feather the transition over a fraction of the
        // frame width without blurring the screenshot or allocating a mask.
        stroke(image, width * 1.26, 0, 0.10 * bezel)
        stroke(image, width * 1.12, 0, 0.24 * bezel)
        stroke(image, width * 1.04, 0, 0.50 * bezel)
        stroke(image, width * 0.97, 0.035, 0.91 * bezel)
        stroke(image, edge * 3, 1, 0.018 * bezel)
        stroke(image, edge * 1.6, 1, 0.085 * bezel)

        // Dark keyline outside the reflection keeps it visible on pale fills.
        stroke(card, edge * 4, 0, 0.09 * bezel)
        stroke(card, edge, 0, 0.60 * bezel)
        context.addPath(card.copy(strokingWithWidth: edge * 3, lineCap: .butt, lineJoin: .miter, miterLimit: 4))
        context.addPath(card.copy(strokingWithWidth: edge, lineCap: .butt, lineJoin: .miter, miterLimit: 4))
        context.clip(using: .evenOdd)
        let colors = [0.42, 0.28, 0.12].map { CGColor(gray: 1, alpha: $0 * bezel) }
        if let light = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: colors as CFArray, locations: nil) {
            let bounds = card.boundingBoxOfPath
            context.drawLinearGradient(
                light, start: CGPoint(x: bounds.minX, y: top),
                end: CGPoint(x: bounds.maxX, y: 2 * bounds.midY - top), options: []
            )
        }
    }

}
