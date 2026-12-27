import CoreGraphics
import Foundation

/// One line of text read in a capture.
struct CaptureTextLine: Codable, Equatable {
    var text: String
    /// Where it is, as a share of the picture, top-left origin. Nil for text from a later moment of a recording than
    /// the one its thumbnail shows.
    var box: CGRect?
}

/// Everything the Library learns about a capture by looking at it, on this Mac. Kept apart from the capture, so it
/// can be made again without touching it.
struct CaptureAnalysis: Codable, Equatable {
    /// When the file read was last modified: a file changed since is read again.
    var modified: Date
    var media: Media
    var lines: [CaptureTextLine] = []
    var category: CaptureCategory
    var sorting = Sorting.byRules
    /// A short description, written by the model.
    var title: String?
    var keywords: [String] = []

    /// Who chose the category.
    enum Sorting: String, Codable {
        /// The rules, until Apple's on-device model is asked.
        case byRules
        case byModel
        /// The model gave no answer (its guardrails, a language it does not speak): the rules' choice stands.
        case declined
    }

    var text: String { lines.map(\.text).joined(separator: "\n") }
}
