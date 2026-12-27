import AppKit
import FoundationModels

/// What a capture shows, as the Library files it. A fixed set, so the sidebar stays short and the on-device model
/// chooses rather than invents. Ported from Screendrop (CC0).
@Generable
enum CaptureCategory: String, Codable, CaseIterable, Identifiable {
    case code, design, website, document, chat, email, data, error, receipt, social, media, settings, other

    var id: Self { self }

    var title: String {
        switch self {
        case .code: "Code"
        case .design: "Design"
        case .website: "Websites"
        case .document: "Documents"
        case .chat: "Conversations"
        case .email: "Email"
        case .data: "Charts & Data"
        case .error: "Errors"
        case .receipt: "Receipts & Orders"
        case .social: "Social"
        case .media: "Photos & Video"
        case .settings: "Settings"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .code: "apple.terminal"
        case .design: "paintpalette"
        case .website: "globe"
        case .document: "doc.text"
        case .chat: "bubble.left.and.bubble.right"
        case .email: "envelope"
        case .data: "chart.bar"
        case .error: "exclamationmark.triangle"
        case .receipt: "receipt"
        case .social: "person.2"
        case .media: "photo.on.rectangle.angled"
        case .settings: "gearshape"
        case .other: "photo.stack"
        }
    }

    /// The meaning the model is given for each category.
    var guidance: String {
        switch self {
        case .code: "source code, terminals, IDEs, diffs, logs, developer tools"
        case .design: "UI designs, mockups, design tools, icons, typography, layouts"
        case .website: "web pages, landing pages, articles in a browser, search results"
        case .document: "documents, notes, PDFs, wikis, slides, long-form text"
        case .chat: "chat and messaging threads, comments, DMs"
        case .email: "email messages and inboxes"
        case .data: "spreadsheets, tables, charts, dashboards, analytics"
        case .error: "error messages, crash reports, warnings, failed builds, alerts"
        case .receipt: "receipts, invoices, orders, payments, bookings, tickets"
        case .social: "social media posts, profiles and feeds"
        case .media: "photos, video frames, artwork, maps, games"
        case .settings: "settings, preferences, system dialogs, configuration screens"
        case .other: "anything that fits none of the others"
        }
    }
}

/// The category without the model: telltale words first, then the app the capture came from.
enum CategoryRules {
    static func category(source: CaptureSource?, text: String, isRecording: Bool) -> CaptureCategory {
        let words = Set(CaptureSearch.fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init))
        if errorWords.intersection(words).count >= 2 { return .error }
        if receiptWords.intersection(words).count >= 2, text.range(of: #"([$€£]|EUR|USD)\s?\d|\d\s?([$€£]|EUR|USD)"#, options: .regularExpression) != nil {
            return .receipt
        }
        if let category = source.flatMap(category(of:)) { return category }
        if codeMarks.count(where: text.contains) >= 3 { return .code }
        if isRecording { return .media }
        return text.count > 400 ? .document : .other
    }

    private static let errorWords: Set = ["error", "errors", "exception", "failed", "failure", "fatal", "traceback", "crash", "crashed", "undefined",
                                          "errore", "errori", "eccezione", "fallito", "fallita"]
    private static let receiptWords: Set = ["total", "subtotal", "invoice", "receipt", "order", "paid", "payment", "tax",
                                            "totale", "subtotale", "fattura", "ricevuta", "ordine", "pagato", "pagamento", "iva"]
    private static let codeMarks = ["func ", "return ", "import ", "const ", "let ", "class ", "def ", "=> ", "();", "{", "}"]

    /// Matched on whole words of the app's name and bundle ID, so "arc" is not found in "search".
    private static let apps: [(CaptureCategory, Set<String>)] = [
        (.code, ["xcode", "terminal", "iterm", "iterm2", "vscode", "code", "cursor", "ghostty", "zed", "jetbrains", "warp", "sublime", "nova", "tower", "github"]),
        (.design, ["figma", "sketch", "pixelmator", "photoshop", "illustrator", "affinity", "framer", "spline", "rive", "canva"]),
        (.chat, ["slack", "messages", "mobilesms", "ichat", "discord", "whatsapp", "telegram", "signal", "teams", "messenger"]),
        (.email, ["mail", "outlook", "spark", "mimestream", "superhuman", "airmail"]),
        (.data, ["numbers", "excel", "tableplus", "sequel", "datagrip"]),
        (.document, ["pages", "word", "notes", "notion", "obsidian", "bear", "craft", "preview", "acrobat", "keynote", "powerpoint", "textedit"]),
        (.website, ["safari", "chrome", "firefox", "arc", "edge", "edgemac", "brave", "orion", "opera", "dia", "vivaldi"]),
        (.media, ["photos", "quicktime", "music", "tv", "maps", "iina", "vlc", "spotify"]),
        (.settings, ["systempreferences", "settings"]),
        (.social, ["twitter", "ivory", "mastodon", "threads", "bluesky"]),
    ]

    private static func category(of source: CaptureSource) -> CaptureCategory? {
        let words = Set(CaptureSearch.fold("\(source.app) \(source.bundleID ?? "")").split { !$0.isLetter && !$0.isNumber }.map(String.init))
        if let match = apps.first(where: { !$0.1.isDisjoint(with: words) }) { return match.0 }
        return source.bundleID.flatMap(declaredCategory)
    }

    /// The category an app declares in its Info.plist, for the apps the list above does not name.
    private static func declaredCategory(_ bundleID: String) -> CaptureCategory? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
              let declared = Bundle(url: url)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String else { return nil }
        return switch declared.replacingOccurrences(of: "public.app-category.", with: "") {
        case "developer-tools": .code
        case "graphics-design": .design
        case "photography", "video", "music", "entertainment", "games": .media
        case "social-networking": .social
        case "productivity", "business", "reference", "education": .document
        case "finance": .data
        default: nil
        }
    }
}
