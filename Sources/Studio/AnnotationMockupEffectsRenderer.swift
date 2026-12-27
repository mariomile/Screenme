import CoreGraphics
import CoreImage

nonisolated enum AnnotationMockupEffectsRenderer {
    /// `CIContext` is immutable after creation and documented for reuse across
    /// render calls; exports run on the editor's actor.
    nonisolated(unsafe) private static let context = CIContext(options: [.cacheIntermediates: false])

    static func frostedBackground(_ image: CGImage, radius: CGFloat, colorSpace: CGColorSpace) -> CGImage? {
        let input = CIImage(cgImage: image)
        let blurred = input.clampedToExtent().applyingGaussianBlur(sigma: radius)
        return context.createCGImage(blurred, from: input.extent, format: .RGBA8, colorSpace: colorSpace)
    }
}
