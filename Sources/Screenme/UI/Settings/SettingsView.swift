import AppKit
import SwiftUI

// MARK: - Window

@MainActor
enum SettingsWindow {
    /// Opens Settings, on `tab` when one is given.
    static func show(tab: SettingsTab? = nil) {
        if let tab { Prefs[Pref.settingsTab] = tab }
        let window = WindowPresenter.shared.show("settings", title: "Screenme Settings", size: CGSize(width: 860, height: 600),
                                                 style: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]) {
            SettingsView()
        }
        window.contentMinSize = CGSize(width: 720, height: 480)
    }
}

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, screenshots, quickAccess, recording, upload, text, shortcuts, permissions, history, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .screenshots: "Screenshots"
        case .quickAccess: "Quick Access"
        case .recording: "Recording"
        case .upload: "Upload"
        case .text: "Text Recognition"
        case .shortcuts: "Shortcuts"
        case .permissions: "Permissions"
        case .history: "History"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .screenshots: "camera.viewfinder"
        case .quickAccess: "rectangle.on.rectangle"
        case .recording: "record.circle.fill"
        case .upload: "link.icloud.fill"
        case .text: "text.viewfinder"
        case .shortcuts: "command"
        case .permissions: "lock.shield.fill"
        case .history: "clock.arrow.circlepath"
        case .about: "info.circle.fill"
        }
    }

    /// What a search finds this page by, besides its title.
    private var keywords: [String] {
        switch self {
        case .general: ["startup", "login", "save folder", "file name", "prefix", "sounds", "menu bar", "welcome guide", "quit"]
        case .screenshots: ["after capture", "draw", "copy", "clipboard", "editor", "pin", "format", "png", "jpeg", "quality", "retina", "cursor", "window shadow",
                            "notch", "desktop icons", "freeze", "crosshair", "magnifier", "self-timer", "color picker", "drawing tools", "sensitive", "redact", "watermark"]
        case .quickAccess: ["cards", "position", "size", "close automatically", "drag"]
        case .recording: ["video", "gif", "report for ai", "auto-crop", "frame rate", "fps", "quality", "cursor", "clicks", "keystrokes", "countdown",
                          "notifications", "microphone", "spoken language", "transcript", "system audio", "webcam", "camera"]
        case .upload: ["s3", "bucket", "link", "share", "r2", "endpoint", "key"]
        case .text: ["ocr", "language", "translate", "qr"]
        case .shortcuts: ["keyboard", "keys", "hotkeys", "macos"]
        case .permissions: ["privacy", "screen recording", "microphone", "camera", "accessibility", "relaunch"]
        case .history: ["captures", "keep", "delete", "storage"]
        case .about: ["version", "update", "github", "license"]
        }
    }

    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespaces)
        return query.isEmpty || ([title] + keywords).contains { $0.localizedStandardContains(query) }
    }
}

/// The Settings shell: a sidebar of tabs with search, and the selected pane. Each pane lives in its own file.
struct SettingsView: View {
    @AppStorage(Pref.settingsTab.name) private var tab = Pref.settingsTab.defaultValue
    @ObservedObject private var permissions = Permissions.shared
    @State private var query = ""
    @FocusState private var listFocused: Bool

    private var results: [SettingsTab] { SettingsTab.allCases.filter { $0.matches(query) } }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 214)
                .background(Palette.workspace.ignoresSafeArea())
            VStack(alignment: .leading, spacing: 0) {
                Text(tab.title)
                    .font(.dsTitle)
                    .padding(.horizontal, Space.xxl + Space.xs)
                    .padding(.bottom, Space.xs)
                pane
                    .scrollContentBackground(.hidden)
                    .toggleStyle(.switch)
                    .id(tab)
                    .transition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.panel.ignoresSafeArea())
            .animation(.fade, value: tab)
        }
        .frame(minWidth: 720, minHeight: 480)
        .polling(every: 2) { permissions.refresh() }
        // The arrow keys work at once; otherwise the search field takes the focus.
        .defaultFocus($listFocused, true)
        // Typing goes to the first page that has it, so "shadow" lands on Screenshots without a click.
        .onChange(of: query) { if !results.contains(tab), let first = results.first { tab = first } }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            searchField
                .padding(.horizontal, Space.l)
                .padding(.vertical, Space.s)
            // A native list: clicking a row or using the arrow keys selects it.
            List(results, selection: Binding<SettingsTab?>(get: { tab }, set: { if let new = $0 { tab = new } })) { item in
                Label { Text(item.title) } icon: { Image(systemName: item.symbol).frame(width: 20) }
                    .listItemTint(.monochrome)
                    .padding(.vertical, Space.xxs)
                    .tag(item)
            }
            .listStyle(.sidebar)
            .focused($listFocused)
            .scrollContentBackground(.hidden)
            .overlay { if results.isEmpty { Text("No Results").foregroundStyle(.secondary) } }
            status
        }
    }

    private var searchField: some View {
        HStack(spacing: Space.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(Palette.secondaryLabel)
            TextField("Search Settings", text: $query).textFieldStyle(.plain)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.tertiaryLabel) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, Space.m)
        .frame(height: 28)
        .background(Palette.fill, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
    }

    /// Whether Screenme can capture right now. When it cannot, a click opens the page that fixes it.
    private var status: some View {
        let ready = permissions.isGranted(.screenRecording)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        return Button { if !ready { tab = .permissions } } label: {
            HStack(spacing: Space.m) {
                Circle().fill(ready ? Palette.success : Palette.warning).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(ready ? "Ready to capture" : "Needs attention").font(.dsCaption.weight(.semibold))
                    Text(ready ? "Version \(version)" : "Allow Screen Recording").font(.dsCaption).foregroundStyle(Palette.secondaryLabel)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Space.xl)
        .padding(.vertical, Space.l)
    }

    @ViewBuilder
    private var pane: some View {
        switch tab {
        case .general: GeneralPane()
        case .screenshots: ScreenshotsPane()
        case .quickAccess: QuickAccessPane()
        case .recording: RecordingPane()
        case .upload: UploadPane()
        case .text: TextRecognitionPane()
        case .shortcuts: ShortcutsPane()
        case .permissions: PermissionsPane()
        case .history: HistoryPane()
        case .about: AboutPane()
        }
    }
}
