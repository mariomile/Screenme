import XCTest
@testable import Screenme

/// Search matches what is known of a capture and the text found in it, and says where in the picture.
final class CaptureSearchTests: XCTestCase {
    private let details = "Today Tuesday October 20 screenshot image Screenme 2026-10-20 at 10.14.png"

    func testNoQueryMatchesEverything() {
        XCTAssertTrue(CaptureSearch.matches(CaptureSearch.tokens("  "), details: details, imageText: nil))
    }

    func testMatchesDetailsWithoutImageText() {
        XCTAssertTrue(CaptureSearch.matches(CaptureSearch.tokens("tuesday screenshot"), details: details, imageText: nil))
        XCTAssertFalse(CaptureSearch.matches(CaptureSearch.tokens("invoice"), details: details, imageText: nil))
    }

    func testMatchesTextInTheImage() {
        let text = "Invoice 4821\nTotal due: 1.250,00 EUR"
        XCTAssertTrue(CaptureSearch.matches(CaptureSearch.tokens("invoice"), details: details, imageText: text))
        XCTAssertTrue(CaptureSearch.matches(CaptureSearch.tokens("1.250,00"), details: details, imageText: text))
        XCTAssertFalse(CaptureSearch.matches(CaptureSearch.tokens("receipt"), details: details, imageText: text))
    }

    func testEveryWordMustMatchInDetailsOrText() {
        let text = "Quarterly report"
        XCTAssertTrue(CaptureSearch.matches(CaptureSearch.tokens("tuesday quarterly"), details: details, imageText: text))
        XCTAssertFalse(CaptureSearch.matches(CaptureSearch.tokens("tuesday annual"), details: details, imageText: text))
    }

    func testCaseAndDiacriticsDoNotMatter() {
        let text = "Résumé de la réunion à Zürich"
        XCTAssertTrue(CaptureSearch.matches(CaptureSearch.tokens("RESUME"), details: details, imageText: text))
        XCTAssertTrue(CaptureSearch.matches(CaptureSearch.tokens("reunion zurich"), details: details, imageText: text))
        XCTAssertTrue(CaptureSearch.matches(CaptureSearch.tokens("réunion"), details: details, imageText: "REUNION"))
    }

    func testExcerptIsTheMatchingLine() {
        let text = "Header\nPlease pay the invoice by Friday\nFooter"
        XCTAssertEqual(CaptureSearch.excerpt(of: text, matching: CaptureSearch.tokens("INVOICE")), "Please pay the invoice by Friday")
        XCTAssertNil(CaptureSearch.excerpt(of: text, matching: CaptureSearch.tokens("receipt")))
        XCTAssertNil(CaptureSearch.excerpt(of: nil, matching: CaptureSearch.tokens("invoice")))
        XCTAssertNil(CaptureSearch.excerpt(of: text, matching: []))
    }

    func testExcerptIsCut() {
        let line = String(repeating: "word ", count: 80) + "needle"
        let excerpt = CaptureSearch.excerpt(of: line, matching: ["needle"], limit: 20)
        XCTAssertEqual(excerpt?.count, 21)
    }

    func testFindsACaptureByAppWindowCategoryNameAndKeywords() {
        let item = CaptureItem(url: URL(fileURLWithPath: "/tmp/a.png"), kind: .image, name: "Checkout bug",
                               source: CaptureSource(app: "Ghostty", bundleID: "com.mitchellh.ghostty", window: "pnpm dev"))
        let analysis = CaptureAnalysis(modified: .now, size: .zero, lines: CaptureTextLines([CaptureTextLine(text: "TypeError")]), category: .error,
                                       title: "Build error", keywords: ["stripe"])
        for query in ["ghostty", "pnpm", "errors", "checkout", "stripe", "build typeerror", "today screenshot", ""] {
            XCTAssertTrue(CaptureSearch.matches(CaptureSearch.tokens(query), item, analysis), query)
        }
        XCTAssertFalse(CaptureSearch.matches(CaptureSearch.tokens("figma"), item, analysis))
        XCTAssertTrue(CaptureSearch.matches(CaptureSearch.tokens("ghostty"), item, nil), "a capture not read yet is found by what is known")
    }

    func testMarksEveryPlaceAWordIsInAtItsShareOfTheLine() {
        let lines = CaptureTextLines([
            CaptureTextLine(text: "abcdefghij", box: CGRect(x: 0.2, y: 0.5, width: 0.5, height: 0.1)),
            CaptureTextLine(text: "later: fg"),
            CaptureTextLine(text: "FG fg", box: CGRect(x: 0, y: 0, width: 1, height: 0.1)),
        ])
        let boxes = CaptureSearch.boxes(of: ["fg"], in: lines)
        XCTAssertEqual(boxes.count, 3, "a line without a place is not marked")
        XCTAssertEqual(boxes[0].minX, 0.45, accuracy: 0.001)
        XCTAssertEqual(boxes[0].width, 0.1, accuracy: 0.001)
        XCTAssertEqual(boxes[2].minX, 0.6, accuracy: 0.001)
        XCTAssertTrue(CaptureSearch.boxes(of: [], in: lines).isEmpty)
    }
}
