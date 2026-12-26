import XCTest
@testable import Screenme

/// Record for Agent: a recording becomes tasks in the user's words, with what was pointed at, ready to send.
@MainActor
final class AgentPromptTests: XCTestCase {
    private let button = RecordingEvent.Element(name: "button \"Pay\"", box: RecordingEvent.Box(x: 400, y: 280, width: 80, height: 40))

    /// One segment per sentence: words are spread over it.
    private func report(_ sentences: [(Double, Double, String)], _ events: [RecordingEvent]) -> AIReport {
        let segments = sentences.map { TranscriptSegment(start: $0.0, end: $0.1, text: $0.2) }
        let words = TranscriptSegment.words(in: segments)
        let recording = RecordingEvents(width: 1000, height: 600, events: events)
        let environment = AIReport.Environment(system: "27.0.1", video: AIReport.Environment.Video(width: 2000, height: 1200, duration: 40),
                                               date: Date(timeIntervalSince1970: 0))
        return AIReport(folder: URL(fileURLWithPath: "/Users/me/Desktop/Report 1", isDirectory: true), environment: environment,
                        narration: segments.isEmpty ? .silent("The recording has no audio.") : .spoken(Transcript(segments: segments, words: words)),
                        recording: recording, keyframes: Keyframes.select(words: words, events: recording, samples: [], duration: 40))
    }

    func testEachSentenceThatPointsOpensATask() {
        let prompt = AgentPrompt(report([
            (0, 2, "So this is the checkout."), (3, 5, "Make this button blue."), (5.5, 7, "It should match the logo."),
            (10, 13, "And this title goes like that one."),
        ], [
            .pin(1, at: CGPoint(x: 412, y: 300), element: button, time: 4),
            .pin(2, at: CGPoint(x: 100, y: 50), time: 11),
            .drawing(.arrow, color: .red, box: CGRect(x: 10, y: 10, width: 90, height: 90), tip: nil, time: 14),
        ]))
        XCTAssertEqual(prompt.tasks.map(\.title), ["Make this button blue", "And this title goes like that one"])
        XCTAssertEqual(prompt.tasks[0].instructions, "So this is the checkout. Make this button blue. It should match the logo.")
        XCTAssertEqual(prompt.tasks[0].pointedAt, ["Dropped pin 1 on button \"Pay\" in the middle (412, 300)"])
        XCTAssertEqual(prompt.tasks[1].pointedAt.count, 2, "two things pointed at in one sentence are one task")
        XCTAssertTrue(prompt.tasks.allSatisfy { !$0.keyframes.isEmpty })
    }

    func testPinsNothingWasSaidAboutAreTasksOfTheirOwn() {
        let prompt = AgentPrompt(report([], [.pin(1, at: CGPoint(x: 412, y: 300), element: button, time: 4), .pin(2, at: .zero, time: 9)]))
        XCTAssertEqual(prompt.tasks.map(\.title), ["Look at button \"Pay\"", "Dropped pin 2 at the top left (0, 0)"])
        XCTAssertEqual(prompt.tasks.map(\.instructions), ["", ""])
        let late = AgentPrompt(report([(0, 2, "Make it blue.")], [.pin(1, at: .zero, time: 1), .pin(2, at: .zero, time: 20)]))
        XCTAssertEqual(late.tasks.count, 2, "a pin long after the words is not about them")
    }

    func testPointingBeforeSpeakingOpensTheNextTask() {
        let prompt = AgentPrompt(report([(8, 9.5, "Make this blue."), (10.8, 12, "And make this red.")], [
            .pin(1, at: .zero, time: 9), .pin(2, at: .zero, time: 10),
        ]))
        XCTAssertEqual(prompt.tasks.map(\.title), ["Make this blue", "And make this red"])
    }

    func testARecordingWithoutPinsOrWordsIsOneTask() {
        XCTAssertEqual(AgentPrompt(report([], [])).tasks.count, 1)
        let spoken = AgentPrompt(report([(0, 2, "The list is slow."), (3, 5, "Make it faster.")], []))
        XCTAssertEqual(spoken.tasks.map(\.instructions), ["The list is slow. Make it faster."])
    }

    func testJoiningATaskToTheOneAboveKeepsEverything() {
        var prompt = AgentPrompt(report([(0, 2, "Make this blue."), (4, 6, "And this red.")], [.pin(1, at: .zero, time: 1), .pin(2, at: .zero, time: 5)]))
        prompt.tasks[1].acceptance = "both change"
        prompt.mergeIntoPrevious(prompt.tasks[1].id)
        XCTAssertEqual(prompt.tasks.count, 1)
        XCTAssertEqual(prompt.tasks[0].instructions, "Make this blue. And this red.")
        XCTAssertEqual(prompt.tasks[0].acceptance, "both change")
        XCTAssertEqual(prompt.tasks[0].pointedAt.count, 2)
        prompt.mergeIntoPrevious(prompt.tasks[0].id)
        XCTAssertEqual(prompt.tasks.count, 1, "the first task has nothing above it")
    }

    func testTheTextHasTasksFramesAndPagesOnce() {
        let report = report([(3, 5, "Make this button blue.")], [
            .page("Checkout", url: "http://localhost:3000/checkout", time: 0), .page("Cart", url: "http://localhost:3000/cart", time: 1),
            .page("Checkout", url: "http://localhost:3000/checkout", time: 2), .pin(1, at: CGPoint(x: 412, y: 300), element: button, time: 4),
        ])
        var prompt = AgentPrompt(report)
        XCTAssertEqual(prompt.pages.map(\.title), ["Checkout", "Cart"])
        XCTAssertFalse(prompt.text(for: report).contains("- Done when: "))
        prompt.tasks[0].acceptance = "the button has the brand blue"
        let text = prompt.text(for: report)
        XCTAssertTrue(text.contains("## 1. Make this button blue\n\nMake this button blue.\n\n- Dropped pin 1 on button \"Pay\""))
        XCTAssertTrue(text.contains("- See `/Users/me/Desktop/Report 1/frames/frame-02.png` (#2, 0:04)"), text)
        XCTAssertTrue(text.contains("- Done when: the button has the brand blue"))
        XCTAssertTrue(text.contains("- Cart: http://localhost:3000/cart"))
    }

    func testTheAnnotateLinkIsTheDocumentedOne() {
        XCTAssertEqual(ShortcutAction.annotateForAI.urlName, "annotate-for-ai")
        XCTAssertEqual(ShortcutAction.captureArea.urlName, "capture-area")
    }

    func testLinksCarryTheMessageWhole() throws {
        let message = AgentApp.message(promptAt: URL(fileURLWithPath: "/Users/me/Desktop/Report 1 & 2+3/prompt.md"), tasks: 2)
        for (agent, key) in [(AgentApp.claudeCode, "q"), (.claudeTerminal, "q"), (.codex, "prompt"), (.cursor, "text")] {
            let items = try XCTUnwrap(URLComponents(url: agent.link(message), resolvingAgainstBaseURL: false)?.queryItems)
            XCTAssertEqual(items, [URLQueryItem(name: key, value: message)], agent.title)
        }
    }

    func testSensitiveNamesAndPagesAreMasked() {
        let events = RecordingEvents(width: 1, height: 1, events: [
            .page("Inbox of ann@example.com", url: "https://mail.example.com/u/ann%40example.com?token=abc123#ann%40example.com", time: 0),
            .app("Mail", window: "Inbox of ann@example.com", time: 0),
            .click(at: .zero, element: "text \"ann@example.com\"", time: 1),
            .pin(1, at: .zero, element: RecordingEvent.Element(name: "link \"ann@example.com\"", box: button.box), time: 2),
        ])
        let masked = String(decoding: (try? events.hidingSensitive().json()) ?? Data(), as: UTF8.self)
        XCTAssertFalse(masked.contains("ann@") || masked.contains("ann%40") || masked.contains("abc123"), masked)
        XCTAssertTrue(masked.contains("https://mail.example.com/u/[redacted]"))
    }

    func testASpokenNumberIsMaskedOverAllItsWords() {
        let words = ["Call", "+39", "333", "1234567", "now."].enumerated()
            .map { TranscriptSegment(start: Double($0.offset), end: Double($0.offset) + 1, text: $0.element) }
        let masked = Narration.spoken(Transcript(segments: [TranscriptSegment(start: 0, end: 5, text: "Call +39 333 1234567 now.")], words: words))
            .hidingSensitive().transcript
        XCTAssertEqual(masked.segments.map(\.text), ["Call [redacted] now."])
        XCTAssertEqual(masked.words.map(\.text), ["Call", "[redacted]", "now."])
        XCTAssertEqual(masked.words[1].end, 4)
    }

    func testALongNameIsCutBetweenWords() {
        let name = String(repeating: "word ", count: 14) + "someone@example.com and more"
        XCTAssertEqual(ScreenElement.describe(role: "text", name: name)?.contains("someone"), false)
    }

    func testAThumbnailStaysInsideTheArea() {
        let area = CGSize(width: 1000, height: 600)
        let corner = PointedShots.crop(around: CGRect(x: 990, y: 590, width: 10, height: 10), in: area)
        XCTAssertTrue(CGRect(origin: .zero, size: area).contains(corner))
        XCTAssertEqual(corner.width, 200)
        XCTAssertEqual(PointedShots.crop(around: CGRect(origin: .zero, size: area), in: area), CGRect(origin: .zero, size: CGSize(width: 1000, height: 600)))
    }
}
