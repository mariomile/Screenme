import AppKit

/// Draws a document into a CGContext. The same code paints the live canvas and the exported file,
/// so what you see is what you save. The context must be y-down with its origin at the canvas top-left.
/// This is the one place that looks at an annotation's kind to decide how it is drawn.
@MainActor
enum EditorRenderer {
    /// - Parameters:
    ///   - layout: where the image sits, and the background around it if any. `state.background` is not read.
    ///   - baseScale: device pixels per context unit before any transform (the window's backing scale on screen, 1 for bitmaps). Needed because CoreGraphics shadows ignore the CTM.
    ///   - hideTextOf: the text annotation being edited inline: its backdrop is drawn, its glyphs are not.
    /// - Returns: false when the picture could not be drawn, for want of memory: what is in `ctx` must not be saved.
    @discardableResult
    static func render(state: EditState, layout: Layout, source: ImageSource, unit: CGFloat, ctx: CGContext,
                       baseScale: CGFloat, hideTextOf: UUID? = nil) -> Bool {
        let canvas = CGRect(origin: .zero, size: layout.canvasSize)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: canvas)
        ctx.interpolationQuality = .high
        if let bg = layout.background { drawBackground(bg.fill, in: canvas, ctx: ctx) }

        // The effects are bitmaps. Zoomed in, more pixels than the file will have would show nothing more.
        let scale = min(hypot(ctx.ctm.a, ctx.ctm.b) * baseScale, max(1, state.outputScale) * 1.01)
        func drawPicture(_ ctx: CGContext, baseScale: CGFloat) -> Bool {
            Self.drawPicture(state: state, layout: layout, source: source, unit: unit, ctx: ctx, baseScale: baseScale,
                             effectScale: scale, hideTextOf: hideTextOf)
        }
        guard let projection = layout.projection else { return drawPicture(ctx, baseScale: baseScale) }

        // Only what is on screen, on whole pixels of the bitmap.
        let shown = ctx.boundingBoxOfClipPath.intersection(canvas)
        guard !shown.isEmpty else { return true }
        let area = onPixels(shown, scale: scale)
        let flat = onPixels(projection.visible(pictureReach(state: state, layout: layout, unit: unit), in: area), scale: scale)
        guard !flat.isEmpty else { return true }
        var drawn = true
        guard let layer = source.layer(flat, scale: scale, draw: { drawn = drawPicture($0, baseScale: 1) }), drawn,
              let turned = source.projected(layer, from: flat, by: projection, onto: area, scale: scale) else { return false }
        drawImage(turned, in: area, ctx: ctx)
        return true
    }

    /// `rect` grown to whole pixels at `scale` per unit: a bitmap of any part then samples the picture at the same
    /// places, and nothing shimmers while the canvas moves.
    private static func onPixels(_ rect: CGRect, scale: CGFloat) -> CGRect {
        guard !rect.isEmpty else { return .zero }
        let pixels = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale).integral
        return CGRect(x: pixels.minX / scale, y: pixels.minY / scale, width: pixels.width / scale, height: pixels.height / scale)
    }

    /// Everything on the background: the image with its frame and shadow, and the annotations.
    private static func drawPicture(state: EditState, layout: Layout, source: ImageSource, unit: CGFloat, ctx: CGContext,
                                    baseScale: CGFloat, effectScale: CGFloat, hideTextOf: UUID?) -> Bool {
        let content = layout.contentRect
        var radius: CGFloat = 0
        if let bg = layout.background {
            radius = min(CGFloat(bg.cornerRadius) * unit, min(content.width, content.height) / 2)
            drawFrame(bg, border: layout.borderWidth, around: content, radius: radius, unit: unit, ctx: ctx, baseScale: baseScale)
        }

        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: content, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.clip()
        if let blur = layout.background?.blur, blur.isActive {
            let key = ImageSource.BlurKey(blur: blur, crop: layout.cropRect, scale: effectScale, fill: state.canvasFill, dim: state.spotlightDim,
                                          marks: state.annotations.filter { $0.kind.isInImage })
            let blurred = source.progressivelyBlurred(key) { layer in
                drawImageLayer(state: state, crop: layout.cropRect, source: source, unit: unit, ctx: layer, baseScale: 1)
            }
            guard let blurred else {
                ctx.restoreGState()
                return false
            }
            drawImage(blurred, in: content, ctx: ctx)
        } else {
            source.forgetBlur()
            ctx.translateBy(x: layout.docOffset.x, y: layout.docOffset.y)
            drawImageLayer(state: state, crop: layout.cropRect, source: source, unit: unit, ctx: ctx, baseScale: baseScale)
        }
        ctx.restoreGState()

        // Annotations may spill past the image onto the background. Without one the image fills the canvas.
        ctx.saveGState()
        ctx.translateBy(x: layout.docOffset.x, y: layout.docOffset.y)
        drawAnnotations(state.annotations, unit: unit, ctx: ctx, baseScale: baseScale, hideTextOf: hideTextOf)
        ctx.restoreGState()
        return true
    }

    /// The cropped image with its redactions, without the look around it, at most `maxPixels` on a side.
    static func preview(of state: EditState, source: ImageSource, maxPixels: CGFloat) -> CGImage? {
        let crop = state.cropRect
        return source.layer(crop, scale: min(1, maxPixels / max(crop.width, crop.height))) { ctx in
            drawImageLayer(state: state, crop: crop, source: source, unit: source.unit, ctx: ctx, baseScale: 1)
        }
    }

    /// The image and everything that reads its pixels, in document coordinates.
    private static func drawImageLayer(state: EditState, crop: CGRect, source: ImageSource, unit: CGFloat, ctx: CGContext, baseScale: CGFloat) {
        ctx.clip(to: crop)
        if state.canvasFill.a > 0 {
            ctx.setFillColor(state.canvasFill.cgColor)
            ctx.fill(crop)
        }
        drawBase(source, ctx: ctx, baseScale: baseScale)
        for a in state.annotations { drawRedaction(a, source: source, unit: unit, ctx: ctx) }
        drawSpotlights(state.annotations, dim: state.spotlightDim, crop: crop, ctx: ctx)
    }

    /// The part of the canvas, and past its edges, that the flat picture paints: what a perspective has to turn.
    private static func pictureReach(state: EditState, layout: Layout, unit: CGFloat) -> CGRect {
        let reach = layout.borderWidth + shadowReach * unit
        let frame = layout.contentRect.insetBy(dx: -reach, dy: -reach)
        return state.annotations.reduce(frame) { reach, a in
            reach.union(a.bounds(unit: unit).offsetBy(dx: layout.docOffset.x, dy: layout.docOffset.y).insetBy(dx: -12 * unit, dy: -12 * unit))
        }.integral
    }

    // MARK: Export

    /// Flattens the document to pixels, or nil when it could not be drawn whole. `opaque` fills transparency with white (for JPEG).
    static func flatten(state: EditState, source: ImageSource, opaque: Bool) -> CGImage? {
        let layout = state.exportLayout
        let scale = state.outputScale
        let w = Int((layout.canvasSize.width * scale).rounded())
        let h = Int((layout.canvasSize.height * scale).rounded())
        guard w > 0, h > 0, w * h < 480_000_000, let ctx = source.makeContext(width: w, height: h, opaque: opaque) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.scaleBy(x: CGFloat(w) / layout.canvasSize.width, y: CGFloat(h) / layout.canvasSize.height)
        if opaque {
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(CGRect(origin: .zero, size: layout.canvasSize))
        }
        guard render(state: state, layout: layout, source: source, unit: source.unit, ctx: ctx, baseScale: 1) else { return nil }
        return ctx.makeImage()
    }

    // MARK: Pieces

    static func drawImage(_ image: CGImage, in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
        ctx.restoreGState()
    }

    private static func drawBase(_ source: ImageSource, ctx: CGContext, baseScale: CGFloat) {
        drawImage(baseImage(source, transform: ctx.ctm, baseScale: baseScale), in: source.bounds, ctx: ctx)
    }

    /// The copy of the image to draw under `transform`. The on-screen context's transform leaves out the Retina
    /// scale: without `baseScale` a capture shown at actual size would be drawn from its half-resolution copy, blurred.
    static func baseImage(_ source: ImageSource, transform: CGAffineTransform, baseScale: CGFloat) -> CGImage {
        source.level(forScale: hypot(transform.a, transform.b) * baseScale)
    }

    /// Pixelate and blur replace the image's pixels under them; other kinds draw nothing here.
    private static func drawRedaction(_ a: Annotation, source: ImageSource, unit: CGFloat, ctx: CGContext) {
        guard case .box(let rect) = a.shape, rect.width >= 1, rect.height >= 1 else { return }
        switch a.kind {
        case .pixelate:
            let block = (5 + 34 * CGFloat(a.style.intensity)) * unit
            guard let (patch, r) = source.pixelated(rect, block: block) else { return }
            ctx.saveGState()
            ctx.interpolationQuality = .none
            drawImage(patch, in: r, ctx: ctx)
            ctx.restoreGState()
        case .blur:
            let sigma = (3 + 26 * CGFloat(a.style.intensity)) * unit
            guard let (patch, r) = source.blurred(rect, sigma: sigma) else { return }
            drawImage(patch, in: r, ctx: ctx)
        default:
            break
        }
    }

    private static func drawSpotlights(_ annotations: [Annotation], dim: Double, crop: CGRect, ctx: CGContext) {
        let spots: [(CGRect, Bool)] = annotations.compactMap { a in
            guard a.kind == .spotlight, case .box(let r) = a.shape, r.width >= 1, r.height >= 1 else { return nil }
            return (r, a.style.ellipseSpot)
        }
        guard !spots.isEmpty else { return }
        ctx.saveGState()
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.setFillColor(CGColor(gray: 0, alpha: CGFloat(dim)))
        ctx.fill(crop.insetBy(dx: -4, dy: -4))
        ctx.setBlendMode(.clear)
        for (rect, ellipse) in spots {
            if ellipse { ctx.fillEllipse(in: rect) } else { ctx.fill(rect) }
        }
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    // MARK: Annotations

    private static func drawAnnotations(_ annotations: [Annotation], unit: CGFloat, ctx: CGContext, baseScale: CGFloat, hideTextOf: UUID?) {
        var number = 0
        for a in annotations {
            if a.kind == .counter { number += 1 }
            draw(a, number: number, unit: unit, ctx: ctx, baseScale: baseScale, hideText: a.id == hideTextOf)
        }
    }

    /// One annotation above the image. Redactions and spotlights are part of the image layer and draw nothing here.
    static func draw(_ a: Annotation, number: Int, unit: CGFloat, ctx: CGContext, baseScale: CGFloat, hideText: Bool = false) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let color = a.style.color.cgColor
        let w = a.strokeWidth * unit
        let opacity = CGFloat(a.style.opacity)

        switch (a.kind, a.shape) {
        case _ where a.kind.isInImage:
            return
        case (.highlighter, .stroke(let points)):
            guard !points.isEmpty else { return }
            ctx.setBlendMode(.multiply)
            ctx.setAlpha(opacity)
            ctx.setStrokeColor(color)
            ctx.setLineWidth(w)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.addPath(smoothPath(points))
            ctx.strokePath()
            return
        default:
            break
        }

        let k = hypot(ctx.ctm.a, ctx.ctm.b) / baseScale
        let layered = a.style.shadow || opacity < 0.999
        if a.style.shadow {
            ctx.setShadow(offset: CGSize(width: 0, height: -2.4 * unit * k), blur: 6 * unit * k, color: CGColor(gray: 0, alpha: 0.4))
        }
        if layered {
            ctx.setAlpha(opacity)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        defer { if layered { ctx.endTransparencyLayer() } }

        switch (a.kind, a.shape) {
        case (.arrow, .segment(_, let p1, _)):
            drawArrow(a, tip: p1, unit: unit, ctx: ctx)
        case (.line, .segment(let p0, let p1, _)):
            ctx.setStrokeColor(color)
            ctx.setLineWidth(w)
            ctx.setLineCap(.round)
            if a.style.dashed { ctx.setLineDash(phase: 0, lengths: [w * 2, w * 2]) }
            ctx.move(to: p0)
            ctx.addLine(to: p1)
            ctx.strokePath()
        case (.rectangle, .box(let rect)), (.ellipse, .box(let rect)):
            drawBoxShape(a, rect: rect, w: w, unit: unit, ctx: ctx)
        case (.pen, .stroke(let points)):
            guard !points.isEmpty else { return }
            ctx.setStrokeColor(color)
            ctx.setLineWidth(w)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            if a.style.dashed { ctx.setLineDash(phase: 0, lengths: [w * 2, w * 2.4]) }
            ctx.addPath(smoothPath(points))
            ctx.strokePath()
        case (.counter, .marker(let center)):
            drawCounter(a, center: center, number: number, unit: unit, ctx: ctx)
        case (.text, .label(let origin, let text)):
            drawText(a, text: text, at: origin, unit: unit, ctx: ctx, hideText: hideText)
        default:
            break
        }
    }

    private static func drawBoxShape(_ a: Annotation, rect: CGRect, w: CGFloat, unit: CGFloat, ctx: CGContext) {
        let color = a.style.color.cgColor
        guard rect.width > 0.5, rect.height > 0.5 else { return }
        let r = a.style.filled ? rect : rect.insetBy(dx: w / 2, dy: w / 2)
        guard r.width > 0, r.height > 0 else { return }
        let path: CGPath
        if a.kind == .ellipse {
            path = CGPath(ellipseIn: r, transform: nil)
        } else {
            let radius = a.style.rounded ? min(min(r.width, r.height) / 2, max(6 * unit, min(r.width, r.height) * 0.18)) : 0
            path = CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        ctx.addPath(path)
        if a.style.filled {
            ctx.setFillColor(color)
            ctx.fillPath()
        } else {
            ctx.setStrokeColor(color)
            ctx.setLineWidth(w)
            ctx.setLineJoin(.round)
            if a.style.dashed { ctx.setLineDash(phase: 0, lengths: [w * 2, w * 2]) }
            ctx.strokePath()
        }
    }

    private static func drawCounter(_ a: Annotation, center: CGPoint, number: Int, unit: CGFloat, ctx: CGContext) {
        let r = a.markerRect(center, unit: unit)
        ctx.setFillColor(a.style.color.cgColor)
        ctx.fillEllipse(in: r)
        let ring = max(1.5 * unit, r.width * 0.06)
        ctx.setStrokeColor(a.style.color.contrast.with(alpha: 0.9).cgColor)
        ctx.setLineWidth(ring)
        ctx.strokeEllipse(in: r.insetBy(dx: ring / 2, dy: ring / 2))

        let text = "\(max(number, 1))" as NSString
        let fontSize = r.width * (text.length > 2 ? 0.4 : text.length > 1 ? 0.5 : 0.58)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: a.style.color.contrast.nsColor,
        ]
        let size = text.size(withAttributes: attrs)
        withFlippedGraphics(ctx) {
            text.draw(at: CGPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2), withAttributes: attrs)
        }
    }

    private static func drawText(_ a: Annotation, text: String, at origin: CGPoint, unit: CGFloat, ctx: CGContext, hideText: Bool) {
        let layout = TextLayout.layout(text: text, at: origin, style: a.style, unit: unit)
        switch a.style.backdrop {
        case .pill:
            ctx.setFillColor(a.style.color.cgColor)
            ctx.addPath(CGPath(roundedRect: layout.box, cornerWidth: layout.radius, cornerHeight: layout.radius, transform: nil))
            ctx.fillPath()
        case .outline:
            let lw = max(2 * unit, a.style.fontSize * unit * 0.085)
            let box = layout.box.insetBy(dx: lw / 2, dy: lw / 2)
            ctx.setStrokeColor(a.style.color.cgColor)
            ctx.setLineWidth(lw)
            ctx.addPath(CGPath(roundedRect: box, cornerWidth: layout.radius, cornerHeight: layout.radius, transform: nil))
            ctx.strokePath()
        case .plain:
            break
        }
        guard !hideText, !text.isEmpty else { return }
        let string = NSAttributedString(string: text, attributes: TextLayout.attributes(a.style, unit: unit))
        withFlippedGraphics(ctx) {
            string.draw(with: CGRect(origin: layout.textOrigin, size: CGSize(width: layout.textSize.width + 8, height: layout.textSize.height + 4)),
                        options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }
    }

    /// Runs AppKit text drawing against a y-down CGContext.
    private static func withFlippedGraphics(_ ctx: CGContext, _ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Paths

    static func smoothPath(_ pts: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = pts.first else { return path }
        path.move(to: first)
        switch pts.count {
        case 1:
            path.addLine(to: first)
        case 2:
            path.addLine(to: pts[1])
        default:
            for i in 1..<(pts.count - 1) {
                let mid = CGPoint(x: (pts[i].x + pts[i + 1].x) / 2, y: (pts[i].y + pts[i + 1].y) / 2)
                path.addQuadCurve(to: mid, control: pts[i])
            }
            path.addLine(to: pts[pts.count - 1])
        }
        return path
    }

    // MARK: Arrow

    /// A tapered arrow: thin at the tail, full width at the head, with a triangular head at `tip`.
    static func arrowPath(_ a: Annotation, tip: CGPoint, unit: CGFloat) -> CGPath {
        let w = a.strokeWidth * unit
        let samples = 48
        let raw = a.centerline(samples: samples)
        let line: [CGPoint] = raw.count > 2 ? raw : (0...samples).map { i in
            let t = CGFloat(i) / CGFloat(samples)
            return CGPoint(x: raw[0].x + (raw[1].x - raw[0].x) * t, y: raw[0].y + (raw[1].y - raw[0].y) * t)
        }
        var cumulative: [CGFloat] = [0]
        for i in 1..<line.count { cumulative.append(cumulative[i - 1] + hypot(line[i].x - line[i - 1].x, line[i].y - line[i - 1].y)) }
        let total = cumulative.last ?? 0
        let path = CGMutablePath()
        guard total > 0.5 else { return path }

        let headLen = min(w * 3.8 + 4 * unit, total * 0.6)
        let headHalf = headLen * 0.42
        let shaftEnd = total - headLen

        func point(at s: CGFloat) -> (CGPoint, CGPoint) {
            var i = 1
            while i < cumulative.count - 1 && cumulative[i] < s { i += 1 }
            let span = max(cumulative[i] - cumulative[i - 1], 0.0001)
            let t = max(0, min(1, (s - cumulative[i - 1]) / span))
            let p = CGPoint(x: line[i - 1].x + (line[i].x - line[i - 1].x) * t, y: line[i - 1].y + (line[i].y - line[i - 1].y) * t)
            let dx = line[i].x - line[i - 1].x, dy = line[i].y - line[i - 1].y
            let len = max(hypot(dx, dy), 0.0001)
            return (p, CGPoint(x: -dy / len, y: dx / len))
        }

        let tailHalf = max(w * 0.12, 0.6 * unit)
        let neckHalf = w * 0.5
        let steps = 40
        var left: [CGPoint] = [], right: [CGPoint] = []
        let shaftReach = min(total, shaftEnd + headLen * 0.12)
        for i in 0...steps {
            let f = CGFloat(i) / CGFloat(steps)
            let s = shaftReach * f
            let (p, n) = point(at: s + 0.001)
            let hw = tailHalf + (neckHalf - tailHalf) * min(s / max(shaftEnd, 0.001), 1)
            left.append(CGPoint(x: p.x + n.x * hw, y: p.y + n.y * hw))
            right.append(CGPoint(x: p.x - n.x * hw, y: p.y - n.y * hw))
        }
        path.move(to: left[0])
        for p in left.dropFirst() { path.addLine(to: p) }
        for p in right.reversed() { path.addLine(to: p) }
        path.closeSubpath()

        let (base, _) = point(at: shaftEnd)
        let dx = tip.x - base.x, dy = tip.y - base.y
        let len = max(hypot(dx, dy), 0.0001)
        let nx = -dy / len, ny = dx / len
        path.move(to: tip)
        // Same winding as the shaft, so the overlap stays filled.
        path.addLine(to: CGPoint(x: base.x - nx * headHalf, y: base.y - ny * headHalf))
        path.addLine(to: CGPoint(x: base.x + nx * headHalf, y: base.y + ny * headHalf))
        path.closeSubpath()
        return path
    }

    private static func drawArrow(_ a: Annotation, tip: CGPoint, unit: CGFloat, ctx: CGContext) {
        let path = arrowPath(a, tip: tip, unit: unit)
        guard !path.isEmpty else { return }
        let w = a.strokeWidth * unit
        if a.style.outline {
            let outlineColor = a.style.color.isLight ? RGBA(0.1, 0.1, 0.12) : RGBA.white
            ctx.addPath(path)
            ctx.setStrokeColor(outlineColor.cgColor)
            ctx.setLineWidth(max(2 * unit, w * 0.62))
            ctx.setLineJoin(.round)
            ctx.strokePath()
        }
        ctx.addPath(path)
        ctx.setFillColor(a.style.color.cgColor)
        ctx.fillPath()
    }
}
