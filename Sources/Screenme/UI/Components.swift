import AppKit
import ServiceManagement
import SwiftUI

// MARK: - Buttons

/// The one style for Screenme's icon buttons and HUD controls, in the sizes the app uses.
struct HUDButtonStyle: ButtonStyle {
    enum Variant {
        /// A symbol on a rounded square that shows on hover.
        case toolbar(width: CGFloat = 28)
        /// All-in-One bar: a large tile, lit when focused by keys or the pointer, darker while pressed.
        case tile(focused: Bool)
        /// Quick Access: a small circle over the preview.
        case circle
        /// Quick Access: a capsule with a title, in the accent color when `prominent`.
        case pill(prominent: Bool = false)
        /// Drawing toolbar and Quick Access: a symbol over its name, in the accent color when `active`.
        case tool(active: Bool = false)
        /// Recording bars: a round symbol on the bar's glass, in the accent color when `active`.
        case bar(active: Bool = false)
    }

    var variant: Variant

    init(_ variant: Variant) { self.variant = variant }

    func makeBody(configuration: Configuration) -> some View {
        HUDButtonBody(configuration: configuration, variant: variant)
    }
}

private struct HUDButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let variant: HUDButtonStyle.Variant
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
        switch variant {
        case .toolbar(let width):
            configuration.label
                .font(.system(size: 14, weight: .medium))
                .frame(width: width, height: 26)
                .foregroundStyle(Color.primary.opacity(enabled ? 0.85 : 0.28))
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(hovering && enabled ? 0.08 : 0))
                )
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        case .tile(let focused):
            configuration.label
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(configuration.isPressed ? 0.18 : focused ? 0.09 : 0))
                )
                .animation(.easeOut(duration: 0.12), value: focused)
                .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
        case .circle:
            pressable(configuration.label
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Palette.label)
                .frame(width: 26, height: 26)
                .background(Palette.panel, in: Circle())
                .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 0.5)))
        case .bar(let active):
            configuration.label
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(active ? Palette.accent : enabled ? Palette.label : Palette.disabledLabel)
                .frame(width: 34, height: 34)
                .background(Circle().fill(active ? Palette.accent.opacity(0.16) : hovering && enabled ? Palette.hoverFill : .clear))
                .contentShape(Circle())
                .onHover { hovering = $0 }
                .animation(.hover, value: active)
        case .tool(let active):
            configuration.label
                .foregroundStyle(active ? Palette.accent : enabled ? Palette.label : Palette.disabledLabel)
                .background(RoundedRectangle(cornerRadius: Radius.thumbnail, style: .continuous)
                    .fill(active ? Palette.accent.opacity(0.16) : configuration.isPressed ? Palette.selectedFill : hovering && enabled ? Palette.hoverFill : .clear))
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .animation(.hover, value: active)
        case .pill(let prominent):
            pressable(configuration.label
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(prominent ? Palette.onAccent : Palette.label)
                .padding(.horizontal, Space.l)
                .frame(height: 28)
                .background(prominent ? Palette.accent : Palette.panel, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 0.5)))
        }
    }

    /// Shrinks and darkens a little while pressed, for the controls over a Quick Access card.
    private func pressable(_ content: some View) -> some View {
        content
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// An SF Symbol button in `HUDButtonStyle`. Its tooltip is the title and what it does; VoiceOver reads the title.
/// Disable it with `.disabled`.
struct SymbolButton: View {
    /// What VoiceOver reads.
    private let title: String
    private let tooltip: String
    private let symbol: String
    private let style: HUDButtonStyle.Variant
    private let action: () -> Void

    init(_ title: String, symbol: String, help: String? = nil, style: HUDButtonStyle.Variant = .toolbar(), action: @escaping () -> Void) {
        self.title = title
        tooltip = Tooltip.text(title, help)
        self.symbol = symbol
        self.style = style
        self.action = action
    }

    var body: some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(HUDButtonStyle(style))
            .help(tooltip)
            .accessibilityLabel(title)
    }
}

/// The one tooltip format: the title on the first line, then what it does.
enum Tooltip {
    static func text(_ title: String, _ help: String?) -> String {
        help.map { "\(title)\n\($0)" } ?? title
    }
}

extension View {
    /// A tooltip in the one format: `title`, then `help` on the next line.
    func help(title: String, _ help: String) -> some View {
        self.help(Tooltip.text(title, help))
    }
}

// MARK: - Small views

/// A keyboard shortcut drawn as separate keycaps: "⇧ ⌘ 4".
struct KeyCaps: View {
    let combo: KeyCombo
    var size: CGFloat = 12

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(Self.parts(combo).enumerated()), id: \.offset) { _, part in
                Text(part)
                    .font(.system(size: size, weight: .medium, design: .rounded))
                    .frame(minWidth: size * 1.7)
                    .padding(.horizontal, part.count > 1 ? 4 : 0)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(combo.display)
    }

    static func parts(_ combo: KeyCombo) -> [String] {
        let display = combo.display
        let modifiers = display.prefix { "⌃⌥⇧⌘".contains($0) }
        let key = String(display.dropFirst(modifiers.count))
        return modifiers.map(String.init) + [key]
    }
}

/// The symbol at the start of a row, in one quiet color. Symbols have different widths; the slot keeps titles aligned.
struct RowSymbol: View {
    let symbol: String

    init(_ symbol: String) { self.symbol = symbol }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Palette.secondaryLabel)
            .frame(width: 22)
            .accessibilityHidden(true)
    }
}

/// The thin line between groups of controls in a bar.
struct BarDivider: View {
    var body: some View {
        Rectangle().fill(Palette.strongHairline).frame(width: 1, height: 20).padding(.horizontal, Space.xs)
    }
}

/// "Allowed", "macOS uses it", "Ready" and the like, as a colored label with the tone's symbol.
struct StatusLabel: View {
    enum Tone {
        case good, warning, neutral

        var symbol: String {
            switch self {
            case .good: "checkmark.circle.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .neutral: "circle.dashed"
            }
        }

        var color: Color {
            switch self {
            case .good: Palette.success
            case .warning: Palette.warning
            case .neutral: .secondary
            }
        }
    }

    let text: String
    let tone: Tone
    var font: Font = .callout

    var body: some View {
        Label(text, systemImage: tone.symbol)
            .font(font)
            .foregroundStyle(tone.color)
            .labelStyle(.titleAndIcon)
    }
}

extension ShortcutStatus {
    var tone: StatusLabel.Tone {
        switch self {
        case .ok: .good
        case .unassigned: .neutral
        case .usedByMacOS, .usedByApp: .warning
        }
    }

    var symbol: String { tone.symbol }

    /// For tight rows: "Ready", "No shortcut", "macOS uses it", "Another app uses it".
    var shortText: String {
        switch self {
        case .usedByMacOS: "macOS uses it"
        case .usedByApp: "Another app uses it"
        default: text
        }
    }
}

/// One permission: icon, what it is for, live status, and one button titled from the status.
struct PermissionRow: View {
    let permission: Permission
    @ObservedObject private var permissions = Permissions.shared

    var body: some View {
        HStack(spacing: 12) {
            RowSymbol(permission.symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(permission.title).font(.body.weight(.medium))
                Text(permission.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if permissions.isGranted(permission) {
                StatusLabel(text: permission.statusText, tone: .good)
            } else {
                HStack(spacing: 8) {
                    StatusLabel(text: permission.statusText, tone: .neutral)
                    GlassCapsuleButton(title: permission.requestTitle, height: GlassMetrics.compactHeight,
                                       isProminent: permission == .screenRecording) { permission.request() }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Bound controls

/// A switch bound to a Bool preference. `detail` shows under the title; `help` is the longer explanation in its tooltip.
struct PrefToggle: View {
    let title: String
    var detail: String?
    var help: String?
    @AppStorage private var value: Bool

    init(_ title: String, _ key: PrefKey<Bool>, detail: String? = nil, help: String? = nil) {
        self.title = title
        self.detail = detail
        self.help = help
        _value = AppStorage(wrappedValue: key.defaultValue, key.name)
    }

    var body: some View {
        let toggle = Toggle(isOn: $value) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }
        if let help { toggle.help(title: title, help) } else { toggle }
    }
}

/// A pop-up bound to an Int preference.
struct PrefIntPicker: View {
    let title: String
    let options: [(label: String, value: Int)]
    @AppStorage private var value: Int

    init(_ title: String, _ key: PrefKey<Int>, options: [(label: String, value: Int)]) {
        self.title = title
        self.options = options
        _value = AppStorage(wrappedValue: key.defaultValue, key.name)
    }

    var body: some View {
        Picker(title, selection: $value) {
            ForEach(options, id: \.value) { Text($0.label).tag($0.value) }
        }
    }
}

// MARK: - Rows shared by Settings and onboarding

/// What happens after a screenshot, for a grouped form.
struct AfterCaptureSection: View {
    var title = "After capture"
    /// Onboarding has no room for the explanation.
    var showsFooter = true

    var body: some View {
        Section {
            PrefToggle("Draw on area captures right away", Pref.afterAreaDraw,
                       help: "Keeps the area where it was with the drawing tools under it. Return copies it and runs the rest.")
            PrefToggle("Show Quick Access", Pref.afterShotQuickAccess)
            PrefToggle("Copy to clipboard", Pref.afterShotCopy)
            PrefToggle("Save to folder", Pref.afterShotSave)
            PrefToggle("Open in editor", Pref.afterShotOpenEditor)
            PrefToggle("Pin to screen", Pref.afterShotPin)
        } header: {
            Text(title)
        } footer: {
            if showsFooter {
                Text("Pick any combination. Copy puts the image on the clipboard, Save puts a file in your save folder (Settings > General). With Open in editor on, the editor opens instead of Quick Access and of drawing on the area in place.")
            }
        }
    }
}

/// The language spoken in recordings, for the transcript in the reports for AI.
struct SpokenLanguagePicker: View {
    @AppStorage(Pref.speechLanguage.name) private var language = Pref.speechLanguage.defaultValue
    @State private var languages: [String] = []

    var body: some View {
        Picker("Spoken language", selection: $language) {
            Text("System language").tag("")
            Divider()
            ForEach(languages, id: \.self) { Text(Self.name($0)).tag($0) }
        }
        .help("The language you speak in recordings, for the transcript in Report for AI and Annotate for AI. It is transcribed on this Mac.")
        .task { languages = await Transcription.languages().sorted { Self.name($0) < Self.name($1) } }
    }

    private static func name(_ code: String) -> String {
        Locale.current.localizedString(forIdentifier: code) ?? code
    }
}

/// The folder Save copies captures to, with a button to choose another.
struct SaveFolderRow: View {
    @AppStorage(Pref.saveDirectory.name) private var saveDirectory = Pref.saveDirectory.defaultValue

    var body: some View {
        LabeledContent("Save folder") {
            HStack {
                Text((saveDirectory as NSString).abbreviatingWithTildeInPath)
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Button("Choose…") { AppState.shared.chooseSaveDirectory() }
            }
        }
    }
}

/// The login item switch, plus the hint macOS needs when the login item waits for approval.
struct LaunchAtLoginToggle: View {
    @ObservedObject private var state = AppState.shared
    @State private var status = SMAppService.mainApp.status

    /// Two rows in a form: the switch, and the approval hint when needed.
    var body: some View {
        Toggle("Launch Screenme at login", isOn: Binding(
            get: { state.launchAtLogin },
            set: {
                state.setLaunchAtLogin($0)
                status = SMAppService.mainApp.status
            }
        ))
        .polling(every: 2) {
            state.refresh()
            status = SMAppService.mainApp.status
        }
        if status == .requiresApproval {
            HStack {
                Label("Approve Screenme in Login Items to finish.", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange)
                Spacer()
                Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
            }
        }
    }
}

// MARK: - Polling

/// Live polling while a view is on screen.
struct PollingModifier: ViewModifier {
    let interval: TimeInterval
    let tick: () -> Void

    func body(content: Content) -> some View {
        content
            .onAppear(perform: tick)
            .onReceive(Timer.publish(every: interval, on: .main, in: .common).autoconnect()) { _ in tick() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in tick() }
    }
}

extension View {
    func polling(every interval: TimeInterval = 1, _ tick: @escaping () -> Void) -> some View {
        modifier(PollingModifier(interval: interval, tick: tick))
    }
}
