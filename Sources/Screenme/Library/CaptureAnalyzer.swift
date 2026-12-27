import AVFoundation
import FoundationModels
import ImageIO
import Vision

/// Looks at captures, all on this Mac, in two steps the index runs apart. `read` is quick: the text, a fingerprint of
/// how it looks for Similar, and a category from `CategoryRules`. `sort` takes a second or two: Apple's on-device
/// model chooses the category and writes a short title and keywords. Ported from Screendrop (CC0).
enum CaptureAnalyzer {
    struct Reading {
        var analysis: CaptureAnalysis
        /// Vision's feature print: the closer two are, the more alike the captures look.
        var print: [Float]
    }

    /// The longest side read, in pixels. Text on a Retina screen stays legible below 5K, and Vision's time grows with the pixels.
    private static let readingSize = 3200

    /// Nil when the file cannot be read. `previous` keeps the model's choice through an edit, instead of falling back
    /// to the rules until the model runs again.
    static func read(_ item: CaptureItem, previous: CaptureAnalysis?) async -> Reading? {
        guard let modified = modificationDate(of: item.url), let media = await Media.of(item) else { return nil }
        let frames = await frames(of: item, duration: media.duration)
        guard let first = frames.first else { return nil }

        var lines = (try? await TextRecognizer.lines(in: first)) ?? []
        // The later moments of a recording add text to find; their lines are not on the thumbnail, so they get no box.
        var seen = Set(lines.map(\.text))
        for frame in frames.dropFirst() {
            for line in (try? await TextRecognizer.lines(in: frame)) ?? [] where seen.insert(line.text).inserted {
                lines.append(CaptureTextLine(text: line.text))
            }
        }

        var analysis = CaptureAnalysis(modified: modified, media: media, lines: lines,
                                       category: CategoryRules.category(source: item.source, text: lines.map(\.text).joined(separator: "\n"), isRecording: item.kind != .image))
        if let previous, previous.sorting == .byModel {
            (analysis.category, analysis.title, analysis.keywords, analysis.sorting) = (previous.category, previous.title, previous.keywords, .byModel)
        }
        return Reading(analysis: analysis, print: (try? featurePrint(of: first)) ?? [])
    }

    static func modificationDate(of url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    // MARK: Frames

    /// The picture, or up to three moments of a recording: what its thumbnail shows, the middle and near the end.
    private static func frames(of item: CaptureItem, duration: TimeInterval?, limit: Int = 3) async -> [CGImage] {
        guard item.kind == .video else { return [Thumbnails.decodeImage(at: item.url, maxPixelSize: readingSize)].compactMap { $0 } }
        let duration = duration ?? 0
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: item.url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1920, height: 1920)
        var frames: [CGImage] = []
        for time in [Thumbnails.frameTime(duration: duration), duration * 0.5, duration * 0.9].prefix(duration > 2 ? limit : 1) {
            if let image = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image { frames.append(image) }
        }
        return frames
    }

    private static func featurePrint(of image: CGImage) throws -> [Float] {
        let request = VNGenerateImageFeaturePrintRequest()
        try VNImageRequestHandler(cgImage: image).perform([request])
        guard let result = request.results?.first, result.elementType == .float else { return [] }
        return result.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    // MARK: The model

    static var isModelAvailable: Bool { SystemLanguageModel.default.availability == .available }

    @Generable
    struct Insight {
        @Guide(description: "The one category that best describes what the capture shows.")
        var category: CaptureCategory
        @Guide(description: "A specific title of two to six words for what the capture shows, such as 'Stripe payout settings' or 'Swift build error in Xcode'. Plain words, no quotes or trailing period.")
        var title: String
        @Guide(description: "Lowercase search keywords for topics, products, people or document types the capture is about.", .maximumCount(5))
        var keywords: [String]
    }

    private static let instructions = """
        You file screenshots and screen recordings in a person's capture library so they can find them later. \
        You are given the app a capture came from, its window title and the text recognized in it. \
        Describe only what the details support; never invent names, numbers or products.
        """

    /// Asks the model to sort a capture that was read. Nil when it cannot answer right now, so it can be asked again.
    static func sort(_ item: CaptureItem, _ analysis: CaptureAnalysis) async -> CaptureAnalysis? {
        var analysis = analysis
        let prompt = prompt(for: item, analysis)
        var insight: Insight?
        do {
            if let image = await frames(of: item, duration: analysis.media.duration, limit: 1).first { insight = try await ask(prompt, image: image) }
            // A picture can be too much for the model; the text alone still works.
            if insight == nil { insight = try await ask(prompt) }
        } catch {
            return nil
        }
        guard let insight else {
            analysis.sorting = .declined
            return analysis
        }
        analysis.category = insight.category
        let title = insight.title.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        analysis.title = title.isEmpty ? nil : title
        analysis.keywords = Set(insight.keywords.map { $0.lowercased().trimmingCharacters(in: .whitespaces) }).filter { !$0.isEmpty }.sorted()
        analysis.sorting = .byModel
        return analysis
    }

    private static func prompt(for item: CaptureItem, _ analysis: CaptureAnalysis) -> String {
        var parts = ["Capture: \(item.kind == .image ? "screenshot" : "screen recording")"]
        if let source = item.source {
            parts.append("App: \(source.app)")
            if let window = source.window { parts.append("Window title: \(window)") }
        }
        parts.append(analysis.text.isEmpty ? "Text in the capture: none" : "Text in the capture, possibly partial:\n\(analysis.text.prefix(1800))")
        parts.append("Categories:\n" + CaptureCategory.allCases.map { "- \($0.rawValue): \($0.guidance)" }.joined(separator: "\n"))
        return parts.joined(separator: "\n\n")
    }

    /// One fresh session per capture, so one capture never colors the next. Nil when the model will not answer this one
    /// (its guardrails, a language it does not speak); throws when it cannot answer now.
    private static func ask(_ prompt: String) async throws -> Insight? {
        try await unlessDeclined {
            try await LanguageModelSession(instructions: instructions)
                .respond(to: prompt, generating: Insight.self, options: GenerationOptions(temperature: 0.2)).content
        }
    }

    /// With the picture, where the model can see (macOS 27).
    private static func ask(_ prompt: String, image: CGImage) async throws -> Insight? {
        guard #available(macOS 27.0, *), SystemLanguageModel.default.capabilities.contains(.vision) else { return nil }
        return try await unlessDeclined {
            try await LanguageModelSession(instructions: instructions)
                .respond(generating: Insight.self, options: GenerationOptions(temperature: 0.2)) {
                    prompt
                    Attachment(image).label("The capture")
                }.content
        }
    }

    private static func unlessDeclined(_ answer: () async throws -> Insight) async throws -> Insight? {
        do { return try await answer() } catch where isPassing(error) { throw error } catch { return nil }
    }

    /// Too many requests, or a model macOS has not finished downloading: nothing to do with the capture.
    static func isPassing(_ error: any Error) -> Bool {
        if #available(macOS 27.0, *) {
            if case .assetsUnavailable = error as? SystemLanguageModel.Error { return true }
            switch error as? LanguageModelError {
            case .rateLimited, .timeout: return true
            default: break
            }
        }
        switch error as? LanguageModelSession.GenerationError {
        case .rateLimited, .assetsUnavailable, .concurrentRequests: return true
        default: return false
        }
    }
}

/// The size in pixels and, for a recording, the length of a capture file, read from its header.
struct Media: Codable, Equatable {
    /// In pixels.
    var size: CGSize
    /// In seconds.
    var duration: TimeInterval?

    static func of(_ item: CaptureItem) async -> Media? {
        guard item.kind == .video else { return Thumbnails.pixelSize(of: item.url).map { Media(size: $0) } }
        let asset = AVURLAsset(url: item.url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (size, transform) = try? await track.load(.naturalSize, .preferredTransform),
              let duration = try? await asset.load(.duration).seconds else { return nil }
        let shown = CGRect(origin: .zero, size: size).applying(transform)
        return Media(size: CGSize(width: abs(shown.width), height: abs(shown.height)), duration: duration.isFinite ? duration : nil)
    }
}
