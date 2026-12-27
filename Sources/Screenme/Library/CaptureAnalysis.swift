import CoreGraphics
import Foundation

/// One line of text read in a capture.
struct CaptureTextLine: Codable, Equatable {
    var text: String
    /// Where it is, as a share of the picture, top-left origin. Nil for text from a later moment of a recording than
    /// the one its thumbnail shows.
    var box: CGRect?
}

/// The lines of text in a capture, saved as an array of lines but held as one string with each line's end and box:
/// a Library's worth of captures would otherwise keep a small allocation for nearly every line.
/// Ported from Screendrop (CC0).
struct CaptureTextLines: Codable, Equatable, RandomAccessCollection {
    /// Every line, joined by newlines.
    private(set) var text = ""
    /// Where each line ends in `text`, in UTF-8 bytes.
    private var ends: [UInt32] = []
    /// Each line's box as x, y, width and height; NaN for a line without one.
    private var boxes: [Float] = []

    init(_ lines: [CaptureTextLine] = []) {
        text = lines.map(\.text).joined(separator: "\n")
        var offset = 0
        for line in lines {
            offset += line.text.utf8.count
            ends.append(UInt32(offset))
            boxes += line.box.map { [Float($0.minX), Float($0.minY), Float($0.width), Float($0.height)] } ?? [.nan, .nan, .nan, .nan]
            offset += 1
        }
    }

    init(from decoder: Decoder) throws { self.init(try [CaptureTextLine](from: decoder)) }
    func encode(to encoder: Encoder) throws { try Array(self).encode(to: encoder) }

    static func == (a: Self, b: Self) -> Bool { a.elementsEqual(b) }

    var startIndex: Int { 0 }
    var endIndex: Int { ends.count }

    subscript(position: Int) -> CaptureTextLine {
        let utf8 = text.utf8
        let start = position == 0 ? 0 : Int(ends[position - 1]) + 1
        let lower = utf8.index(utf8.startIndex, offsetBy: start)
        let upper = utf8.index(lower, offsetBy: Int(ends[position]) - start)
        let box = boxes[position * 4..<position * 4 + 4].map { CGFloat($0) }
        return CaptureTextLine(text: String(decoding: utf8[lower..<upper], as: UTF8.self),
                               box: box[0].isNaN ? nil : CGRect(x: box[0], y: box[1], width: box[2], height: box[3]))
    }
}

/// Everything the Library learns about a capture by looking at it, on this Mac. Kept apart from the capture, so it
/// can be made again without touching it.
struct CaptureAnalysis: Codable, Equatable {
    /// Bump to look at every capture again after the reading changes.
    static let currentVersion = 1

    var version = Self.currentVersion
    /// When the file read was last modified: a file changed since is read again.
    var modified: Date
    /// In pixels.
    var size: CGSize
    /// In seconds, for a recording.
    var duration: TimeInterval?
    var lines = CaptureTextLines()
    var category: CaptureCategory
    /// True once Apple's on-device model chose the category; the rules' choice stands until then.
    var sortedByModel = false
    /// The model gave no answer (its guardrails, a language it does not speak): it is not asked again.
    var modelDeclined = false
    /// A short description, written by the model.
    var title: String?
    var keywords: [String] = []

    var text: String { lines.text }
}
