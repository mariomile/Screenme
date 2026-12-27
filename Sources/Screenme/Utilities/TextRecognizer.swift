import CoreGraphics
import Foundation
import Vision

/// On-device text recognition with Vision, plus QR and barcode payloads.
enum TextRecognizer {
    /// Recognized text in reading order. Honors `Pref.ocrKeepLineBreaks` unless `keepLineBreaks` is given, and
    /// `Pref.ocrDetectQR`. When the selection is mostly a QR or barcode, returns just its payload.
    /// `priority` is lower for work nobody waits for.
    static func recognize(_ image: CGImage, priority: TaskPriority = .userInitiated, keepLineBreaks: Bool? = nil) async throws -> String {
        let keepLineBreaks = keepLineBreaks ?? Prefs[Pref.ocrKeepLineBreaks]
        let detectCodes = Prefs[Pref.ocrDetectQR]
        let language = Prefs[Pref.ocrLanguage]
        return try await Task.detached(priority: priority) {
            try run(image, keepLineBreaks: keepLineBreaks, detectCodes: detectCodes, language: language)
        }.value
    }

    /// Every line of text in reading order with where it is, then the payload of every code, for the Library.
    /// Runs at the priority of the task that asks.
    static func lines(in image: CGImage) async throws -> [CaptureTextLine] {
        let (rows, codes) = try read(image, detectCodes: Prefs[Pref.ocrDetectQR], language: Prefs[Pref.ocrLanguage])
        func shown(_ box: CGRect) -> CGRect { CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height) }
        return rows.joined().map { CaptureTextLine(text: $0.text.replacingOccurrences(of: "\n", with: " "), box: shown($0.box)) }
            + codePayloads(codes).map { CaptureTextLine(text: $0.replacingOccurrences(of: "\n", with: " ")) }
    }

    /// Boxes around the text `SensitiveInfo` flags and around faces, in image pixels with a top-left origin, one per match.
    static func sensitiveBoxes(in image: CGImage) async throws -> [CGRect] {
        let language = Prefs[Pref.ocrLanguage]
        return try await Task.detached(priority: .userInitiated) {
            try findSensitive(image, language: language)
        }.value
    }

    // MARK: Pipeline

    /// Languages Vision reads, as identifiers ("it-IT") for `Pref.ocrLanguage`.
    static var supportedLanguages: [String] {
        (try? VNRecognizeTextRequest().supportedRecognitionLanguages()) ?? []
    }

    /// The text as rows of lines, and the codes when asked. `language` is a Vision identifier, or empty to detect it.
    private static func read(_ image: CGImage, detectCodes: Bool, language: String) throws -> (rows: [[Line]], codes: [VNBarcodeObservation]) {
        let textRequest = VNRecognizeTextRequest()
        textRequest.recognitionLevel = .accurate
        textRequest.usesLanguageCorrection = true
        if language.isEmpty {
            textRequest.automaticallyDetectsLanguage = true
        } else {
            textRequest.recognitionLanguages = [language]
        }

        var requests: [VNRequest] = [textRequest]
        let barcodeRequest = VNDetectBarcodesRequest()
        if detectCodes { requests.append(barcodeRequest) }

        try VNImageRequestHandler(cgImage: image, options: [:]).perform(requests)
        return (readingOrder(textRequest.results ?? []), detectCodes ? barcodeRequest.results ?? [] : [])
    }

    private static func run(_ image: CGImage, keepLineBreaks: Bool, detectCodes: Bool, language: String) throws -> String {
        let (rows, codes) = try read(image, detectCodes: detectCodes, language: language)
        let payloads = codePayloads(codes)
        let text = format(rows, keepLineBreaks: keepLineBreaks)

        guard !payloads.isEmpty else { return text }
        let payloadText = payloads.joined(separator: "\n")

        // The selection is mostly the code (or has no text): the payload is what the user wants.
        let coverage = largestCodeCoverage(codes)
        if text.isEmpty || coverage >= 0.3 { return payloadText }

        // Text first, then the code, unless the text already contains it.
        let unique = payloads.filter { !text.contains($0) }
        return unique.isEmpty ? text : text + "\n" + unique.joined(separator: "\n")
    }

    /// Language correction stays off: it "fixes" keys, card numbers and addresses into words.
    private static func findSensitive(_ image: CGImage, language: String) throws -> [CGRect] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        if language.isEmpty {
            request.automaticallyDetectsLanguage = true
        } else {
            request.recognitionLanguages = [language]
        }
        let faces = VNDetectFaceRectanglesRequest()
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request, faces])

        let width = CGFloat(image.width), height = CGFloat(image.height)
        func pixels(_ box: CGRect) -> CGRect { // Normalized, bottom-left origin.
            CGRect(x: box.minX * width, y: (1 - box.maxY) * height, width: box.width * width, height: box.height * height)
        }
        let faceBoxes = (faces.results ?? []).map { pixels($0.boundingBox) }
        return faceBoxes + (request.results ?? []).flatMap { observation -> [CGRect] in
            guard let candidate = observation.topCandidates(1).first else { return [] }
            return SensitiveInfo.matches(in: candidate.string).compactMap { match in
                (try? candidate.boundingBox(for: match.range)?.boundingBox).map(pixels)
            }
        }
    }

    // MARK: Barcodes

    private static func codePayloads(_ results: [VNBarcodeObservation]) -> [String] {
        var seen = Set<String>()
        return results
            .sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }
            .compactMap { $0.payloadStringValue }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private static func largestCodeCoverage(_ results: [VNBarcodeObservation]) -> CGFloat {
        results.filter { $0.payloadStringValue?.isEmpty == false }
            .map { $0.boundingBox.width * $0.boundingBox.height }
            .max() ?? 0
    }

    // MARK: Reading order

    private struct Line {
        let text: String
        let box: CGRect // normalized, bottom-left origin
    }

    private static func readingOrder(_ observations: [VNRecognizedTextObservation]) -> [[Line]] {
        let lines: [Line] = observations.compactMap { observation in
            guard let candidate = observation.topCandidates(1).first, !candidate.string.isEmpty else { return nil }
            return Line(text: candidate.string, box: observation.boundingBox)
        }
        // Top to bottom, then group lines that share a visual row (columns, table cells).
        let sorted = lines.sorted { $0.box.midY > $1.box.midY }
        var rows: [[Line]] = []
        for line in sorted {
            if let last = rows.last, let anchor = last.first, sameRow(anchor.box, line.box) {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX } }
    }

    private static func sameRow(_ a: CGRect, _ b: CGRect) -> Bool {
        let overlap = min(a.maxY, b.maxY) - max(a.minY, b.minY)
        return overlap > min(a.height, b.height) * 0.5
    }

    private static func format(_ rows: [[Line]], keepLineBreaks: Bool) -> String {
        guard !rows.isEmpty else { return "" }
        var output = ""
        var previous: [Line]?
        for row in rows {
            let joined = row.map(\.text).joined(separator: " ")
            if let previous {
                if keepLineBreaks {
                    // A gap taller than a line is a paragraph break.
                    let height = max(row.map(\.box.height).max() ?? 0, previous.map(\.box.height).max() ?? 0)
                    let gap = (previous.map(\.box.minY).min() ?? 0) - (row.map(\.box.maxY).max() ?? 0)
                    output += gap > height * 0.9 ? "\n\n" : "\n"
                } else {
                    output += " "
                }
            }
            output += joined
            previous = row
        }
        return output.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
