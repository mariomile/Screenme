import XCTest
@testable import Studio

/// Cutting the video by its transcript: what is suggested, and what a cut takes with it.
final class TranscriptEditTests: XCTestCase {
    /// One word every half second, said in 0.4 seconds.
    private func words(_ text: String) -> [RecordingTranscriptWord] {
        text.split(separator: " ").enumerated().map { index, word in
            RecordingTranscriptWord(text: (index == 0 ? "" : " ") + word, start: Double(index) / 2, end: Double(index) / 2 + 0.4)
        }
    }

    private func fillers(_ text: String) -> [String] {
        let words = words(text)
        return TranscriptEditPlanner.fillerIndices(in: words).map { words[$0].displayText }
    }

    private func retakes(_ text: String) -> [String] {
        let words = words(text)
        return TranscriptEditPlanner.retakeRanges(in: words).map { words[$0].map(\.displayText).joined(separator: " ") }
    }

    func testItalianHesitationsAreFillers() {
        XCTAssertEqual(fillers("Ciao, M, oggi ehm subito AM senza"), ["M,", "ehm", "AM"])
        XCTAssertEqual(fillers("alle 9 AM una am ora M4 e 30 M dopo"), [])
    }

    func testASentenceStartedOverIsARetakeAndADoubledWordIsNot() {
        XCTAssertEqual(retakes("Adesso clicco sul bottone adesso clicco sul bottone per passare"), ["Adesso clicco sul bottone"])
        XCTAssertEqual(retakes("è molto molto bello e a poco a poco piano piano cresce"), [])
        XCTAssertEqual(retakes("la la pagina"), ["la"])
    }

    func testAWordCutNeverReachesTheWordsBesideIt() throws {
        let words = words("uno due tre")
        let cut = try XCTUnwrap(TranscriptEditPlanner.cutRange(forWordsAt: 1...1, in: words, sourceDuration: 2))
        XCTAssertEqual(cut.lowerBound, 0.45, accuracy: 0.001)
        XCTAssertEqual(cut.upperBound, 0.95, accuracy: 0.001)
    }
}
