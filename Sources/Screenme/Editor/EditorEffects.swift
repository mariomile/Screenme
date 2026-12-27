import CoreImage
import CoreImage.CIFilterBuiltins
import simd

/// The picture turned in space, as if photographed at an angle. All zero is the flat picture.
/// The camera model comes from Screendrop (CC0).
struct Perspective: Codable, Equatable {
    /// Degrees around the vertical axis.
    var turn = 0.0
    /// Degrees around the horizontal axis.
    var tilt = 0.0
    /// Degrees in the plane of the screen.
    var roll = 0.0
    /// The lens angle in degrees: a wider one makes the near side larger.
    var lens = 24.0
    /// Size of the turned picture, 1 for its own.
    var zoom = 1.0

    /// The lens alone shows nothing on a picture that is not turned.
    var isActive: Bool { turn != 0 || tilt != 0 || roll != 0 || zoom != 1 }

    static let angles = -45.0...45.0
    static let lenses = 18.0...70.0
    static let zooms = 0.5...1.5
}

extension Perspective {
    /// Fields added later decode with their defaults, so an older edit sidecar still opens.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        try c.decodeIfPresent(.turn, into: &turn)
        try c.decodeIfPresent(.tilt, into: &tilt)
        try c.decodeIfPresent(.roll, into: &roll)
        try c.decodeIfPresent(.lens, into: &lens)
        try c.decodeIfPresent(.zoom, into: &zoom)
    }
}

/// Where a `Perspective` puts each point of the canvas, and back.
struct Projection: Equatable {
    private let forward: simd_double3x3
    private let inverse: simd_double3x3
    private let center: CGPoint
    /// How much closer to the camera a step to the right and a step down bring a point, as a fraction of the camera's
    /// distance: at 1 the point has reached the camera.
    private let approach: CGVector
    private let size: CGSize

    /// The picture at `rect` turns around its center.
    init(_ perspective: Perspective, of rect: CGRect) {
        func rotation(_ degrees: Double, _ axis: SIMD3<Double>) -> simd_double3x3 {
            simd_double3x3(simd_quatd(angle: degrees * .pi / 180, axis: axis))
        }
        let turned = rotation(perspective.tilt, [1, 0, 0]) * rotation(perspective.turn, [0, 1, 0])
        let halfLens = perspective.lens * .pi / 360
        let distance = Double(max(rect.width, rect.height)) * (0.35 + 0.5 / tan(halfLens))

        // A point (x, y) of the picture lands at (X, Y, Z) once turned, and is seen from `distance` in front of it:
        // (X, Y) * distance / (distance - Z).
        let x = turned.columns.0, y = turned.columns.1
        let seen = simd_double3x3(columns: ([x.x * distance, x.y * distance, -x.z],
                                            [y.x * distance, y.y * distance, -y.z],
                                            [0, 0, distance]))
        let center = SIMD2(Double(rect.midX), Double(rect.midY))
        let place = Self.translation(center) * rotation(perspective.roll, [0, 0, 1])
            * simd_double3x3(diagonal: [perspective.zoom, perspective.zoom, 1])
        forward = place * seen * Self.translation(-center)
        inverse = forward.inverse
        self.center = CGPoint(x: rect.midX, y: rect.midY)
        approach = CGVector(dx: x.z / distance, dy: y.z / distance)
        size = rect.size
    }

    private static func translation(_ by: SIMD2<Double>) -> simd_double3x3 {
        simd_double3x3(columns: ([1, 0, 0], [0, 1, 0], [by.x, by.y, 1]))
    }

    func project(_ p: CGPoint) -> CGPoint { apply(forward, to: p) }
    func unproject(_ p: CGPoint) -> CGPoint { apply(inverse, to: p) }

    /// A point behind the camera, or past the horizon on the way back, has no image: it stops shortly before, on its
    /// way out from the center.
    private func apply(_ matrix: simd_double3x3, to p: CGPoint) -> CGPoint {
        let middle = matrix * SIMD3(Double(center.x), Double(center.y), 1)
        var r = matrix * SIMD3(Double(p.x), Double(p.y), 1)
        let least = 0.1 * middle.z
        if r.z < least { r = middle + (r - middle) * ((middle.z - least) / (middle.z - r.z)) }
        return CGPoint(x: r.x / r.z, y: r.y / r.z)
    }

    /// The part of `flat` to paint for what shows in `area` once turned: nothing that lands outside it, and nothing so
    /// close to the camera, or behind it, that it has no image. Empty when none of it shows.
    func visible(_ flat: CGRect, in area: CGRect) -> CGRect {
        // The picture itself always fits before the camera. What spills past it, toward the camera, may not.
        let nearest = abs(approach.dx) * size.width / 2 + abs(approach.dy) * size.height / 2
        let room = nearest > 0 ? 0.85 / nearest : .infinity
        var kept = flat
        func cut(_ step: CGFloat, half: CGFloat, middle: CGFloat, _ low: inout CGFloat, _ high: inout CGFloat) {
            if step > 0 { high = min(high, middle + half * room) } else if step < 0 { low = max(low, middle - half * room) }
        }
        var (left, right, top, bottom) = (kept.minX, kept.maxX, kept.minY, kept.maxY)
        cut(approach.dx, half: size.width / 2, middle: center.x, &left, &right)
        cut(approach.dy, half: size.height / 2, middle: center.y, &top, &bottom)
        guard left < right, top < bottom else { return .zero }
        kept = CGRect(x: left, y: top, width: right - left, height: bottom - top)

        // Each side of `area` is a straight line on the flat picture too: cut along the four of them.
        let rows = forward.transpose
        let sides = [rows.columns.0 - rows.columns.2 * area.minX, rows.columns.2 * area.maxX - rows.columns.0,
                     rows.columns.1 - rows.columns.2 * area.minY, rows.columns.2 * area.maxY - rows.columns.1]
        var shape = [Handle.tl, .tr, .br, .bl].map { $0.point(in: kept) }
        for side in sides {
            func inside(_ p: CGPoint) -> CGFloat { simd_dot(side, SIMD3(Double(p.x), Double(p.y), 1)) }
            shape = shape.indices.flatMap { index -> [CGPoint] in
                let a = shape[index], b = shape[(index + 1) % shape.count]
                let from = inside(a), to = inside(b)
                let start = from >= 0 ? [a] : []
                guard (from >= 0) != (to >= 0) else { return start }
                let t = from / (from - to)
                return start + [CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)]
            }
        }
        guard !shape.isEmpty else { return .zero }
        return Annotation.boundingBox(shape).insetBy(dx: -2, dy: -2).intersection(kept)
    }
}

/// Blur that grows away from a sharp area, to lead the eye to it. The geometry comes from Screendrop (CC0).
struct ProgressiveBlur: Codable, Equatable {
    enum Shape: String, Codable, CaseIterable, Identifiable {
        case circle, band
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    var shape = Shape.circle
    /// 0...1, 0 for no blur.
    var strength = 0.0
    /// How much of the picture stays sharp, 0...1.
    var focus = 0.35
    /// How gradually the blur grows, 0...1.
    var softness = 0.55
    /// The band's slope in degrees, 0 for a horizontal one.
    var angle = 0.0
    /// The middle of the sharp area, as fractions of the picture from its top left.
    var center = CGPoint(x: 0.5, y: 0.5)

    var isActive: Bool { strength > 0 }
}

extension ProgressiveBlur {
    /// Fields added later decode with their defaults, so an older edit sidecar still opens.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        try c.decodeIfPresent(.shape, into: &shape)
        try c.decodeIfPresent(.strength, into: &strength)
        try c.decodeIfPresent(.focus, into: &focus)
        try c.decodeIfPresent(.softness, into: &softness)
        try c.decodeIfPresent(.angle, into: &angle)
        try c.decodeIfPresent(.center, into: &center)
    }

    /// `picture` blurred. Sizes follow its shorter side, so a preview and an export look the same.
    func applied(to picture: CIImage) -> CIImage {
        let extent = picture.extent
        let side = min(extent.width, extent.height)
        let filter = CIFilter.maskedVariableBlur()
        filter.inputImage = picture.clampedToExtent()
        filter.mask = mask(over: extent, side: side)
        filter.radius = Float(max(0.5, side * strength * 0.05))
        return filter.outputImage?.cropped(to: extent) ?? picture
    }

    /// Black where the picture stays sharp, white where it is fully blurred.
    private func mask(over extent: CGRect, side: CGFloat) -> CIImage? {
        // Core Image counts from the bottom left.
        let middle = CGPoint(x: extent.minX + center.x * extent.width, y: extent.maxY - center.y * extent.height)
        let corners = [CGPoint(x: extent.minX, y: extent.minY), CGPoint(x: extent.maxX, y: extent.minY),
                       CGPoint(x: extent.minX, y: extent.maxY), CGPoint(x: extent.maxX, y: extent.maxY)]
        let transition = side * (0.1 + softness * 0.48)
        /// From a detail to the farthest corner.
        func sharp(_ distances: [CGFloat]) -> CGFloat {
            let least = side * 0.04
            return least + focus * max(0, (distances.max() ?? least) - least)
        }

        switch shape {
        case .circle:
            let radius = sharp(corners.map { hypot($0.x - middle.x, $0.y - middle.y) })
            let gradient = CIFilter.radialGradient()
            gradient.center = middle
            gradient.radius0 = Float(radius)
            gradient.radius1 = Float(radius + transition)
            gradient.color0 = .black
            gradient.color1 = .white
            return gradient.outputImage?.cropped(to: extent)
        case .band:
            let slope = angle * .pi / 180
            let across = CGVector(dx: sin(slope), dy: cos(slope))
            let half = sharp(corners.map { abs(($0.x - middle.x) * across.dx + ($0.y - middle.y) * across.dy) })
            func side(_ sign: CGFloat) -> CIImage? {
                func point(_ distance: CGFloat) -> CGPoint {
                    CGPoint(x: middle.x + across.dx * sign * distance, y: middle.y + across.dy * sign * distance)
                }
                let gradient = CIFilter.smoothLinearGradient()
                gradient.point0 = point(half)
                gradient.point1 = point(half + transition)
                gradient.color0 = .black
                gradient.color1 = .white
                return gradient.outputImage
            }
            let both = CIFilter.maximumCompositing()
            both.inputImage = side(1)
            both.backgroundImage = side(-1)
            return both.outputImage?.cropped(to: extent)
        }
    }
}
