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
        case .history: "Library"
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
        case .history: "square.stack.3d.up"
        case .about: "info.circle.fill"
        }
    }

    /// Other words for what is on the page, and what has no stored setting. The settings themselves are in `AgentSetting.all`.
    private var synonyms: String {
        switch self {
        case .general: "startup login folder welcome guide quit"
        case .screenshots: "capturing while when picker drawing tools add redact sensitive info png jpeg retina close copying selecting"
        case .quickAccess: "position automatically dragging into save to folder when"
        case .recording: "gif fps video file editor create auto-crop frames webcam while audio"
        case .upload: "link share cloudflare backblaze aws test connection"
        case .text: "ocr detect codes"
        case .shortcuts: "keyboard keys hotkeys macos"
        case .permissions: "privacy screen recording microphone camera accessibility relaunch"
        case .history: "history keep captures for delete storage"
        case .about: "version update github license"
        }
    }

    /// True when every word of `query` is in the page's title, its settings or their synonyms.
    func matches(_ query: String) -> Bool {
        let settings = AgentSetting.all.filter { $0.section == self }.flatMap { [$0.key, $0.summary] }
        return CaptureSearch.matches(CaptureSearch.tokens(query), details: ([title, synonyms] + settings).joined(separator: " "), imageText: nil)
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
