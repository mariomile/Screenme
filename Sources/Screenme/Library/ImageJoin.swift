import Foundation

/// Several screenshots made into one, opened in the editor.
enum ImageJoin: CaseIterable {
    case beforeAfter, sideBySide, stacked

    /// Only screenshots join, and Before & After takes exactly two.
    static func available(for items: [CaptureItem]) -> [ImageJoin] {
        guard items.count >= 2, items.allSatisfy({ $0.kind == .image }) else { return [] }
        return allCases.filter { $0 != .beforeAfter || items.count == 2 }
    }

    var title: String {
        switch self {
        case .beforeAfter: BeforeAfter.title
        case .sideBySide: "Combine Side by Side"
        case .stacked: "Combine Stacked"
        }
    }

    var symbol: String {
        switch self {
        case .beforeAfter: BeforeAfter.symbol
        case .sideBySide: "rectangle.split.3x1"
        case .stacked: "rectangle.split.1x2"
        }
    }

    var help: String {
        switch self {
        case .beforeAfter: BeforeAfter.help
        case .sideBySide: "Joins the selected screenshots into one image, side by side, and opens it in the editor."
        case .stacked: "Joins the selected screenshots into one image, one above the other, and opens it in the editor."
        }
    }

    @MainActor
    func perform(_ items: [CaptureItem]) {
        switch self {
        case .beforeAfter:
            let pair = items.sorted { $0.date < $1.date }
            ImageCombiner.beforeAfterAndEdit(before: pair[0], after: pair[1])
        case .sideBySide: ImageCombiner.combineAndEdit(items, layout: .sideBySide)
        case .stacked: ImageCombiner.combineAndEdit(items, layout: .stacked)
        }
    }
}
