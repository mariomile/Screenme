import AppKit

extension Pref {
    static let agentApp = PrefKey(name: "agentApp", defaultValue: AgentApp.claudeCode)
}

/// The coding agents Screenme can open with a prompt already written. Each waits for the user to press Return.
enum AgentApp: String, CaseIterable, Identifiable {
    case claudeCode, claudeTerminal, codex, cursor

    var id: Self { self }

    var title: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .claudeTerminal: "Claude Code in Terminal"
        case .codex: "Codex"
        case .cursor: "Cursor"
        }
    }

    /// The link that opens a new session with `prompt` in its message box.
    func link(_ prompt: String) -> URL {
        let start = switch self {
        case .claudeCode: "claude://code/new?q="
        case .claudeTerminal: "claude-cli://open?q="
        case .codex: "codex://new?prompt="
        case .cursor: "cursor://anysphere.cursor-deeplink/prompt?text="
        }
        return URL(string: start + prompt.addingPercentEncoding(withAllowedCharacters: .alphanumerics.intersection(.init(charactersIn: "\u{0}"..."\u{7F}")))!)!
    }

    /// Whether an app on this Mac opens its links.
    var isInstalled: Bool { NSWorkspace.shared.urlForApplication(toOpen: link("")) != nil }

    /// What an agent is sent: a pointer to the prompt file, short enough for any of their links.
    static func message(promptAt url: URL, tasks: Int) -> String {
        "Read `\(url.path)` and do the \(tasks == 1 ? "task" : "\(tasks) tasks") in it. I made it with Screenme from a recording of my screen; the frames it names are next to it."
    }
}
