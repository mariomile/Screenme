import AppKit
import SwiftUI

// MARK: - 0 Welcome

struct WelcomeStep: View {
    var body: some View {
        StepPage(title: "Welcome to Screenme",
                 subtitle: "Capture your screen and hand it to an agent. Set it up in a minute.") {
            VStack(alignment: .leading, spacing: Space.xl) {
                feature("camera.viewfinder", "Capture anything", "Areas, windows, screens and long pages.")
                feature("video.fill", "Record and share", "Video with your voice, or a GIF.")
                feature("sparkles", "Show an agent what to fix", "Talk and draw, then paste the report.")
            }
            .padding(.top, Space.m)
        }
    }

    private func feature(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: Space.l) {
            RowSymbol(symbol)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).font(.dsHeadline)
                Text(detail).foregroundStyle(Palette.secondaryLabel)
            }
        }
    }
}

// MARK: - 1 Screen Recording

struct ScreenRecordingStep: View {
    @ObservedObject private var state = AppState.shared
    @ObservedObject private var permissions = Permissions.shared

    var body: some View {
        StepPage(title: "Allow Screen Recording",
                 subtitle: "macOS asks for this before any app can capture the screen. Screenme never sends your screen anywhere.") {
            if permissions.isGranted(.screenRecording) {
                GroupCard { StatusLabel(text: "Screen Recording is on", tone: .good, font: .body) }
                    .transition(.popIn)
            } else {
                GroupCard {
                    instruction(1, "Open System Settings.")
                    instruction(2, "Turn on Screenme under Screen & System Audio Recording.")
                    instruction(3, "Come back here and relaunch.")
                }
                HStack(spacing: GlassMetrics.gap) {
                    GlassCapsuleButton(title: "Open System Settings") { Permission.screenRecording.request() }
                    GlassCapsuleButton(title: "Relaunch") { state.relaunch() }
                }
                Text("macOS applies the permission only to a fresh launch. Screenme restarts and brings you back here.")
                    .font(.dsCaption).foregroundStyle(Palette.secondaryLabel).fixedSize(horizontal: false, vertical: true)
            }
        }
        .motion(value: permissions.isGranted(.screenRecording))
        .polling(every: 0.8) { Permissions.shared.refresh() }
    }

    private func instruction(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.l) {
            Text("\(number)").font(.dsNumeric).foregroundStyle(Palette.secondaryLabel)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - 2 Shortcuts

struct ShortcutsStep: View {
    @ObservedObject private var shortcuts = ShortcutsModel.shared

    private let actions: [ShortcutAction] = [.allInOne, .captureArea, .captureFullscreen, .captureText, .recordScreen, .annotateForAI]

    var body: some View {
        StepPage(title: "Your shortcuts",
                 subtitle: "Screenme takes over the macOS screenshot keys. You can change any of them later in Settings.") {
            GroupCard {
                ForEach(actions) { action in row(action) }
            }
            // Each screenshot app that is running adds a row.
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    MacOSShortcutsBlock(listsEach: false)
                    RivalAppsBlock()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onAppear { shortcuts.refresh() }
    }

    private func row(_ action: ShortcutAction) -> some View {
        let status = shortcuts.status(for: action)
        return HStack(spacing: Space.m) {
            Text(action.title)
            Spacer()
            if status.isWarning { StatusLabel(text: status.shortText, tone: status.tone, font: .dsCaption).lineLimit(1) }
            if let combo = shortcuts.combo(for: action) { KeyCaps(combo: combo, size: 11) }
        }
    }
}

// MARK: - 3 Optional permissions

struct OptionalPermissionsStep: View {
    var body: some View {
        StepPage(title: "Optional permissions",
                 subtitle: "Only some features need these. Allow what you plan to use and skip the rest.") {
            GroupCard {
                PermissionRow(permission: .microphone)
                PermissionRow(permission: .camera)
                PermissionRow(permission: .accessibility)
            }
        }
        .polling(every: 1) { Permissions.shared.refresh() }
    }
}

// MARK: - 4 Preferences

struct PreferencesStep: View {
    var body: some View {
        StepPage(title: "Make it yours",
                 subtitle: "All of this is in Settings too.") {
            Form {
                Section {
                    LaunchAtLoginToggle()
                    SaveFolderRow()
                    SpokenLanguagePicker()
                }
                AfterCaptureSection(title: "After a screenshot", showsFooter: false)
            }
            .formStyle(.grouped)
            .toggleStyle(.switch)
            .scrollContentBackground(.hidden)
            // A grouped form insets its cards; this puts them back on the page's edge.
            .padding(.horizontal, -Space.xxl)
        }
    }
}

// MARK: - 5 Done

struct DoneStep: View {
    @ObservedObject private var shortcuts = ShortcutsModel.shared

    private static let agentCommand = "claude mcp add screenme -- /Applications/Screenme.app/Contents/Helpers/screenme mcp"

    private var combo: KeyCombo? { shortcuts.combo(for: .captureArea) }

    var body: some View {
        StepPage(title: "You are all set",
                 subtitle: "Screenme lives in your menu bar. Take your first capture now.") {
            GroupCard {
                if let combo {
                    HStack {
                        Text("Capture an area")
                        Spacer()
                        KeyCaps(combo: combo, size: 14)
                    }
                    if shortcuts.system.macOSShortcut(using: combo) != nil {
                        StatusLabel(text: "macOS still uses this shortcut", tone: .warning)
                        GlassCapsuleButton(title: "Open Shortcuts Settings") { SettingsWindow.show(tab: .shortcuts) }
                    }
                } else {
                    Text("Use the Screenme icon in the menu bar to start a capture.")
                }
            }
            GroupCard {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Connect your agent").font(.dsHeadline)
                    Text("Lets Claude Code take captures and read reports by itself. Paste this in a terminal:")
                        .foregroundStyle(Palette.secondaryLabel).fixedSize(horizontal: false, vertical: true)
                }
                Text(Self.agentCommand)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                GlassCapsuleButton(title: "Copy Command", systemImage: "doc.on.doc") {
                    Clipboard.copyText(Self.agentCommand)
                    Toast.show("Command copied", symbol: "doc.on.clipboard")
                }
            }
        }
        .onAppear { Prefs[Pref.onboardingDone] = true }
    }
}
