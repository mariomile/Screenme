import XCTest
@testable import Screenme

/// Settings search finds a page by the names written on it.
final class SettingsSearchTests: XCTestCase {
    func testControlTitlesFindTheirPage() {
        let titles: [SettingsTab: [String]] = [
            .general: ["Play sounds", "Show menu bar icon", "File name prefix", "Welcome guide", "Quit"],
            .screenshots: ["Show Quick Access", "Copy to clipboard", "Save to folder", "Pin to screen", "Format", "Save at Retina resolution",
                           "Show cursor", "Capture window shadow", "Hide notch", "Hide desktop icons while capturing",
                           "Freeze screen while selecting", "Show crosshair", "Show magnifier", "Self-timer", "Color picker",
                           "Close editor after copying", "Drawing tools", "Hide sensitive info when sharing", "Add watermark"],
            .quickAccess: ["Position", "Card size", "Close automatically", "Close after dragging into an app",
                           "Save to folder when it closes automatically"],
            .recording: ["Copy file to clipboard", "Open in video editor", "Create report for AI", "Auto-crop frames", "Frame rate", "Quality",
                         "Smooth cursor", "Highlight clicks", "Show keystrokes", "Countdown", "Hide desktop icons while recording",
                         "Hide notifications", "Record microphone", "Record system audio", "Show webcam"],
            .upload: ["Endpoint", "Region", "Bucket", "Access Key ID", "Secret Access Key", "Public URL", "Test Connection"],
            .text: ["Language", "Keep line breaks", "Detect QR codes", "Translate into"],
            .history: ["Keep captures for"],
        ]
        for (tab, titles) in titles {
            for title in titles { XCTAssertTrue(tab.matches(title), "\(title) does not find \(tab.title)") }
        }
    }

    func testSearchNarrowsThePages() {
        XCTAssertEqual(SettingsTab.allCases.filter { $0.matches("shadow") }, [.screenshots])
        XCTAssertEqual(SettingsTab.allCases.filter { $0.matches(" ") }, SettingsTab.allCases)
        XCTAssertTrue(SettingsTab.allCases.allSatisfy { !$0.matches("xyzzy") })
    }
}
