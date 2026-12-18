import XCTest
@testable import Screenme

/// At actual size the canvas starts on a whole point, so each image pixel lands on one screen pixel.
final class ViewportTests: XCTestCase {
    func testCanvasOriginSitsOnWholePoints() {
        // An odd pixel width at 2x would otherwise put the canvas a quarter point, half a screen pixel, off.
        var viewport = Viewport(layout: Layout.make(crop: CGRect(x: 0, y: 0, width: 1885, height: 1193), background: nil), unit: 2)
        viewport.viewSize = CGSize(width: 1201, height: 900)
        viewport.fit()
        XCTAssertEqual(viewport.zoom, viewport.actualSize)
        viewport.setPan(CGPoint(x: 0.3, y: -0.7))
        let origin = viewport.canvasOrigin
        XCTAssertEqual(origin.x, origin.x.rounded())
        XCTAssertEqual(origin.y, origin.y.rounded())
    }

    /// Over an area capture the image stays on the pixels it was taken from: nothing zooms or pans it, and a crop
    /// leaves what it keeps where it was.
    func testAPinnedImageNeverMoves() {
        let home = CGPoint(x: 32, y: 32)
        for unit in [CGFloat(1), 2] {
            let image = CGRect(x: 0, y: 0, width: 401 * unit, height: 251 * unit)
            var viewport = Viewport(layout: .make(crop: image, background: nil), unit: unit, pinned: home)
            viewport.viewSize = CGSize(width: 465, height: 315)
            viewport.fit()
            viewport.setPan(CGPoint(x: 40, y: -25))
            viewport.zoom(to: 3, anchor: .zero)
            XCTAssertEqual(viewport.canvasRect, CGRect(origin: home, size: CGSize(width: 401, height: 251)))

            let kept = CGPoint(x: 100 * unit, y: 80 * unit)
            let before = viewport.toView(kept)
            viewport.layout = .make(crop: CGRect(x: 60 * unit, y: 40 * unit, width: 200 * unit, height: 100 * unit), background: nil)
            viewport.fit()
            XCTAssertEqual(viewport.toView(kept), before)
            XCTAssertEqual(viewport.canvasRect, CGRect(x: 92, y: 72, width: 200, height: 100))
        }
    }
}
