import XCTest
@testable import Screenme

/// Perspective, progressive blur and border: marks land where they are clicked, the file matches, and what was
/// hidden stays hidden.
@MainActor
final class EditorLookTests: PrefsSandboxTestCase {
    private let size = CGSize(width: 600, height: 400)

    /// Fine black and white stripes, which a blur turns gray.
    private func source() throws -> ImageSource {
        let image = try XCTUnwrap(CGImage.drawn(width: 600, height: 400, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) { ctx in
            for x in stride(from: 0, to: 600, by: 4) {
                ctx.setFillColor(CGColor(gray: x % 8 == 0 ? 0 : 1, alpha: 1))
                ctx.fill(CGRect(x: x, y: 0, width: 4, height: 400))
            }
        })
        return ImageSource(image: image, unit: 1)
    }

    private func state(_ change: (inout BackgroundSettings) -> Void) -> EditState {
        var state = EditState(cropRect: CGRect(origin: .zero, size: size))
        state.background = BackgroundSettings(enabled: true, padding: 20, fill: .solid(RGBA(hex: 0x00FF00)), cornerRadius: 0, shadow: 0)
        change(&state.background)
        return state
    }

    /// RGBA of the pixel at `p`, y down.
    private func pixel(_ image: CGImage, _ p: CGPoint) throws -> [Int] {
        let one = try XCTUnwrap(image.cropping(to: CGRect(x: p.x.rounded(), y: p.y.rounded(), width: 1, height: 1)))
        var bytes = [UInt8](repeating: 0, count: 4)
        let ctx = try XCTUnwrap(CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return bytes.map(Int.init)
    }

    func testAFlatPictureHasNoProjection() {
        XCTAssertNil(state { _ in }.exportLayout.projection)
        XCTAssertNil(state { $0.perspective.lens = 60 }.exportLayout.projection, "a lens alone changes nothing")
    }

    func testAPointClickedOnATurnedPictureIsThePointDrawn() throws {
        let layout = state { $0.perspective = Perspective(turn: 35, tilt: -20, roll: 12, lens: 50, zoom: 0.8) }.exportLayout
        for p in [CGPoint(x: 0, y: 0), CGPoint(x: 600, y: 400), CGPoint(x: 123, y: 321), CGPoint(x: 300, y: 200)] {
            let back = layout.canvasToDoc(layout.docToCanvas(p))
            XCTAssertEqual(back.x, p.x, accuracy: 0.001)
            XCTAssertEqual(back.y, p.y, accuracy: 0.001)
        }
        let center = layout.docToCanvas(CGPoint(x: 300, y: 200))
        XCTAssertEqual(center.x, layout.contentRect.midX, accuracy: 0.001, "the picture turns around its center")
    }

    /// The exported pixels follow the same geometry the canvas uses for clicks.
    func testAMarkIsExportedWhereTheGeometrySaysItIs() throws {
        var state = state { $0.perspective = Perspective(turn: 30, tilt: 15, roll: -8, lens: 40, zoom: 0.9) }
        let spots = [CGPoint(x: 60, y: 60), CGPoint(x: 540, y: 340), CGPoint(x: 560, y: 40)]
        for spot in spots {
            var box = Annotation(kind: .rectangle, style: ToolStyle(color: RGBA(1, 0, 0)), at: .zero)
            box.style.filled = true
            box.shape = .box(CGRect(x: spot.x - 12, y: spot.y - 12, width: 24, height: 24))
            state.annotations.append(box)
        }
        let image = try XCTUnwrap(EditorRenderer.flatten(state: state, source: try source(), opaque: false))
        XCTAssertEqual(CGSize(width: image.width, height: image.height), state.exportLayout.canvasSize)
        for spot in spots {
            let color = try pixel(image, state.exportLayout.docToCanvas(spot))
            XCTAssertGreaterThan(color[0], 240)
            XCTAssertLessThan(color[1], 15)
        }
        XCTAssertEqual(try pixel(image, CGPoint(x: 2, y: 2))[1], 255, "the background stays flat behind it")
    }

    func testTheBlurGrowsAwayFromTheSharpArea() throws {
        let state = state { $0.blur = ProgressiveBlur(shape: .circle, strength: 1, focus: 0, softness: 0, center: CGPoint(x: 0.25, y: 0.5)) }
        let image = try XCTUnwrap(EditorRenderer.flatten(state: state, source: try source(), opaque: false))
        let content = state.exportLayout.contentRect
        /// The gap between a black and a white stripe.
        func contrast(at x: CGFloat) throws -> Int {
            let row = try stride(from: x, to: x + 8, by: 1).map { try pixel(image, CGPoint(x: content.minX + $0, y: content.midY))[0] }
            return try XCTUnwrap(row.max()) - XCTUnwrap(row.min())
        }
        XCTAssertGreaterThan(try contrast(at: 150), 240)
        XCTAssertLessThan(try contrast(at: 500), 20)
    }

    /// The blur reads the picture after redaction: what was pixelated does not come back, and moving a redaction moves it.
    func testABlurredPictureKeepsItsRedactions() throws {
        var state = state { $0.blur = ProgressiveBlur(strength: 0.5, focus: 1) }
        let source = try source()
        let before = try XCTUnwrap(EditorRenderer.flatten(state: state, source: source, opaque: false))
        var hidden = Annotation(kind: .pixelate, style: ToolKind.pixelate.traits.style, at: .zero)
        hidden.shape = .box(CGRect(x: 200, y: 150, width: 200, height: 100))
        state.annotations = [hidden]
        let after = try XCTUnwrap(EditorRenderer.flatten(state: state, source: source, opaque: false))
        let content = state.exportLayout.contentRect
        let black = CGPoint(x: content.minX + 298, y: content.midY)
        XCTAssertLessThan(try pixel(before, black)[0], 20)
        XCTAssertGreaterThan(try pixel(after, black)[0], 60)
    }

    func testTheBorderGoesAroundThePictureWithoutCoveringIt() throws {
        let state = state { $0.border = 2.5; $0.borderColor = RGBA(1, 0, 0) }
        let image = try XCTUnwrap(EditorRenderer.flatten(state: state, source: try source(), opaque: false))
        let content = state.exportLayout.contentRect
        XCTAssertEqual(try pixel(image, CGPoint(x: content.minX - 5, y: content.midY)), [255, 0, 0, 255])
        XCTAssertEqual(try pixel(image, CGPoint(x: content.minX - 15, y: content.midY)), [0, 255, 0, 255])
        XCTAssertEqual(try pixel(image, CGPoint(x: content.minX + 1, y: content.midY)), [0, 0, 0, 255])
    }

    /// 2.5% of the shorter side is 10 pixels here. The canvas grows for it, or no padding would leave no border.
    func testTheBorderHasRoomWithoutPadding() throws {
        let state = state { $0.border = 2.5; $0.padding = 0; $0.borderColor = RGBA(1, 0, 0) }
        let image = try XCTUnwrap(EditorRenderer.flatten(state: state, source: try source(), opaque: false))
        XCTAssertEqual(CGSize(width: image.width, height: image.height), CGSize(width: 620, height: 420))
        XCTAssertEqual(try pixel(image, CGPoint(x: 5, y: 210)), [255, 0, 0, 255])
    }

    /// A mark left far outside the crop would reach behind the camera: the picture is still drawn.
    func testAFarMarkOutsideTheCropDoesNotTakeThePictureAway() throws {
        for (turn, tilt) in [(-45.0, 0.0), (45, 45), (-45, -45), (45, -45)] {
            for far in [CGPoint(x: 9000, y: 200), CGPoint(x: -9000, y: 200), CGPoint(x: 300, y: 9000)] {
                var state = state { $0.perspective = Perspective(turn: turn, tilt: tilt, lens: 70); $0.shadow = 1 }
                var box = Annotation(kind: .rectangle, style: ToolStyle(color: RGBA(1, 0, 0)), at: .zero)
                box.shape = .box(CGRect(origin: far, size: CGSize(width: 50, height: 50)))
                state.annotations = [box]
                let image = try XCTUnwrap(EditorRenderer.flatten(state: state, source: try source(), opaque: false))
                let center = try pixel(image, state.exportLayout.docToCanvas(CGPoint(x: 300, y: 200)))
                XCTAssertEqual(center[0], center[1], "the gray picture, not the green background")
            }
        }
    }

    /// Past the horizon there is no picture to click: the point stays in front of the camera, on the right side.
    func testAClickPastTheHorizonStaysOnItsSide() {
        let layout = state { $0.perspective = Perspective(turn: 45, tilt: 45, lens: 70) }.exportLayout
        let canvas = CGRect(origin: .zero, size: layout.canvasSize).insetBy(dx: -400, dy: -400)
        for corner in [Handle.tl, .tr, .bl, .br] {
            let clicked = corner.point(in: canvas)
            let shown = layout.docToCanvas(layout.canvasToDoc(clicked))
            XCTAssertEqual((shown.x - canvas.midX).sign, (clicked.x - canvas.midX).sign)
            XCTAssertEqual((shown.y - canvas.midY).sign, (clicked.y - canvas.midY).sign)
            XCTAssertLessThan(abs(layout.canvasToDoc(clicked).x), 20_000)
        }
    }

    /// Zoomed in, only what is on screen is turned, and it is the same picture.
    func testAPartOfATurnedPictureMatchesTheWhole() throws {
        let state = state { $0.perspective = Perspective(turn: 30, tilt: 15, lens: 40); $0.blur = ProgressiveBlur(strength: 0.6) }
        let source = try source()
        let whole = try XCTUnwrap(EditorRenderer.flatten(state: state, source: source, opaque: false))
        let layout = state.exportLayout
        let part = CGRect(x: 250, y: 150, width: 200, height: 120)
        let ctx = try XCTUnwrap(source.makeContext(width: whole.width, height: whole.height, opaque: false))
        ctx.translateBy(x: 0, y: CGFloat(whole.height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.clip(to: part)
        XCTAssertTrue(EditorRenderer.render(state: state, layout: layout, source: source, unit: 1, ctx: ctx, baseScale: 1))
        let image = try XCTUnwrap(ctx.makeImage())
        for x in stride(from: 256, to: 444, by: 17) {
            let p = CGPoint(x: x, y: 210)
            let a = try pixel(whole, p), b = try pixel(image, p)
            XCTAssertLessThan(abs(a[0] - b[0]), 40, "at \(x)")
        }
        XCTAssertEqual(try pixel(image, CGPoint(x: 100, y: 100)), [0, 0, 0, 0])
    }

    func testASavedLookBringsBackEveryEffect() throws {
        let c = EditorController(item: CaptureItem(url: URL(fileURLWithPath: "/tmp/editor-test.png"), kind: .image), source: try source())
        let look = state { $0.border = 4; $0.perspective.turn = 20; $0.blur.strength = 0.3 }.background
        c.updateBackground { $0 = look }
        c.savePreset(named: "Tilted")
        c.updateBackground { $0 = BackgroundSettings() }

        c.applyPreset(try XCTUnwrap(EditorStore.presets().first))
        XCTAssertEqual(c.state.background, look)
    }

    /// The canvas stays in the part of the window the tools and the look card leave free.
    func testTheCanvasFitsBesideTheControls() {
        var viewport = Viewport(layout: .make(crop: CGRect(x: 0, y: 0, width: 4000, height: 2000), background: nil), unit: 2)
        viewport.viewSize = CGSize(width: 1000, height: 700)
        viewport.margins = NSEdgeInsets(top: 0, left: 0, bottom: 120, right: 290)
        viewport.fit()
        XCTAssertLessThanOrEqual(viewport.canvasRect.maxX, 710)
        XCTAssertLessThanOrEqual(viewport.canvasRect.maxY, 580)
        XCTAssertEqual(viewport.canvasRect.midX, 355, accuracy: 1)
    }
}
