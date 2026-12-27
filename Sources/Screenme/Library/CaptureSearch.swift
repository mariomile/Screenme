import CoreGraphics
import Foundation

/// What a search matches: every word of the query must appear in what is known of the capture (its name, app, window,
/// category, date and kind) or in the text found in it. Case and accents do not matter.
enum CaptureSearch {
    /// The words of `query`, folded for comparing.
    static func tokens(_ query: String) -> [String] {
        fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// True when every token is in `details` or in `imageText`. No tokens matches everything.
    static func matches(_ tokens: [String], details: String, imageText: String?) -> Bool {
        guard !tokens.isEmpty else { return true }
        let details = fold(details)
        let text = imageText.map(fold)
        return tokens.allSatisfy { details.contains($0) || text?.contains($0) == true }
    }

    /// The line of the image text that holds the first token found in it, cut to `limit` characters.
    /// Nil when the text has none of the tokens.
    static func excerpt(of imageText: String?, matching tokens: [String], limit: Int = 140) -> String? {
        guard let imageText, !tokens.isEmpty else { return nil }
        for line in imageText.split(whereSeparator: \.isNewline) {
            let folded = fold(String(line))
            guard tokens.contains(where: folded.contains) else { continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.count > limit ? String(trimmed.prefix(limit)) + "…" : trimmed
        }
        return nil
    }

    /// What is known of a capture besides the text in it.
    static func details(of item: CaptureItem, analysis: CaptureAnalysis?) -> String {
        let day = item.date.formatted(.dateTime.weekday(.wide).month(.wide).day().year())
        let kind = switch item.kind {
        case .image: "screenshot image"
        case .video: "recording video"
        case .gif: "recording gif"
        }
        let calendar = Calendar.current
        var parts = [
            calendar.isDateInToday(item.date) ? "Today" : calendar.isDateInYesterday(item.date) ? "Yesterday" : "",
            day,
            item.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
            item.date.formatted(.dateTime.day().month(.wide)),
            item.date.formatted(.iso8601.year().month().day()),
            item.date.formatted(date: .omitted, time: .shortened),
            kind,
            item.url.lastPathComponent,
        ]
        parts += [item.name, item.source?.app, item.source?.window, analysis?.category.title, analysis?.title].compactMap { $0 }
        return (parts + (analysis?.keywords ?? [])).joined(separator: " ")
    }

    static func matches(_ tokens: [String], _ item: CaptureItem, _ analysis: CaptureAnalysis?) -> Bool {
        tokens.isEmpty || matches(tokens, details: details(of: item, analysis: analysis), imageText: analysis?.text)
    }

    /// Where the query's words are in the picture, as shares of it. Vision gives a box per line, so a word's place is
    /// worked out from its share of the line's characters.
    static func boxes(of tokens: [String], in lines: [CaptureTextLine], limit: Int = 24) -> [CGRect] {
        guard !tokens.isEmpty else { return [] }
        var boxes: [CGRect] = []
        for line in lines {
            guard let box = line.box else { continue }
            let text = fold(line.text)
            for token in tokens {
                var rest = text.startIndex..<text.endIndex
                while let found = text.range(of: token, range: rest) {
                    let start = CGFloat(text.distance(from: text.startIndex, to: found.lowerBound)) / CGFloat(text.count)
                    let share = CGFloat(token.count) / CGFloat(text.count)
                    boxes.append(CGRect(x: box.minX + box.width * start, y: box.minY, width: box.width * share, height: box.height))
                    if boxes.count == limit { return boxes }
                    rest = found.upperBound..<text.endIndex
                }
            }
        }
        return boxes
    }

    static func fold(_ string: String) -> String {
        string.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
