import AVFoundation
import Speech

extension Pref {
    /// The language spoken in recordings, like it-IT; "" = the Mac's language and region.
    static let speechLanguage = PrefKey(name: "speechLanguage", defaultValue: "")
}

/// On-device transcription of an audio file, in timed segments and timed words. SpeechAnalyzer where it
/// covers the Mac and the language, SFSpeechRecognizer limited to on-device recognition elsewhere. Nothing leaves the Mac.
enum Transcription {
    enum Failure: LocalizedError {
        case notAllowed, unavailable

        var errorDescription: String? {
            switch self {
            case .notAllowed: "Speech recognition is not allowed (System Settings > Privacy & Security > Speech Recognition)."
            case .unavailable: "On-device speech recognition is not available for this language."
            }
        }
    }

    /// Asks for speech recognition the first time; macOS remembers the answer.
    static func authorize() async -> Bool {
        if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
            await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { _ in continuation.resume() }
            }
        }
        return SFSpeechRecognizer.authorizationStatus() == .authorized
    }

    /// The languages this Mac can transcribe, as identifiers like it-IT.
    static func languages() async -> [String] {
        if SpeechTranscriber.isAvailable {
            return await SpeechTranscriber.supportedLocales.map { $0.identifier(.bcp47) }
        }
        return SFSpeechRecognizer.supportedLocales().map { $0.identifier(.bcp47) }
    }

    static var spokenLanguage: Locale {
        let language = Prefs[Pref.speechLanguage]
        return language.isEmpty ? .current : Locale(identifier: language)
    }

    static func transcribe(_ audio: URL) async throws -> Transcript {
        guard await authorize() else { throw Failure.notAllowed }
        let spoken = spokenLanguage
        if SpeechTranscriber.isAvailable,
           let locale = await SpeechTranscriber.supportedLocale(equivalentTo: spoken) {
            return try await analyze(audio, locale: locale)
        }
        return try await recognize(audio, locale: spoken)
    }

    private static func analyze(_ audio: URL, locale: Locale) async throws -> Transcript {
        // The time of each word, for the keyframes: who said what while which frame was on screen.
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
        // The language model downloads once, the first time a language is used.
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await install.downloadAndInstall()
        }
        let file = try AVAudioFile(forReading: audio)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        async let collected = transcriber.results.reduce(into: Transcript()) { transcript, result in
            let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            let segment = TranscriptSegment(start: result.range.start.seconds, end: result.range.end.seconds, text: text)
            transcript.segments.append(segment)
            var words: [TranscriptSegment] = []
            for run in result.text.runs {
                guard let range = run[AttributeScopes.SpeechAttributes.TimeRangeAttribute.self] else { continue }
                let piece = TranscriptSegment(start: range.start.seconds, end: range.end.seconds,
                                              text: String(result.text[run.range].characters))
                words += TranscriptSegment.words(in: [piece])
            }
            transcript.words += words.isEmpty ? TranscriptSegment.words(in: [segment]) : words
        }
        if let last = try await analyzer.analyzeSequence(from: file) {
            try await analyzer.finalizeAndFinish(through: last)
        } else {
            await analyzer.cancelAndFinishNow()
        }
        return try await collected
    }

    // MARK: Languages and Macs SpeechTranscriber does not cover

    private static func recognize(_ audio: URL, locale: Locale) async throws -> Transcript {
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.supportsOnDeviceRecognition else { throw Failure.unavailable }
        let request = SFSpeechURLRecognitionRequest(url: audio)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        var collector: WordCollector?
        let words = try await withCheckedThrowingContinuation { continuation in
            collector = WordCollector(continuation)
            _ = recognizer.recognitionTask(with: request, delegate: collector!)
        }
        // The delegate is held here until the task has finished.
        withExtendedLifetime(collector) {}
        return Transcript(segments: TranscriptSegment.sentences(from: words), words: words)
    }

    /// Long files come back as several final results; the task says when the last one is in.
    private final class WordCollector: NSObject, SFSpeechRecognitionTaskDelegate {
        private var continuation: CheckedContinuation<[TranscriptSegment], Error>?
        private var words: [TranscriptSegment] = []

        init(_ continuation: CheckedContinuation<[TranscriptSegment], Error>) {
            self.continuation = continuation
        }

        func speechRecognitionTask(_ task: SFSpeechRecognitionTask, didFinishRecognition result: SFSpeechRecognitionResult) {
            words += result.bestTranscription.segments.map {
                TranscriptSegment(start: $0.timestamp, end: $0.timestamp + $0.duration, text: $0.substring)
            }
        }

        func speechRecognitionTask(_ task: SFSpeechRecognitionTask, didFinishSuccessfully successfully: Bool) {
            // A file with no speech ends unsuccessfully: that is an empty transcript, not an error.
            continuation?.resume(returning: words)
            continuation = nil
        }
    }
}
