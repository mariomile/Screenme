import AppKit
import SwiftUI

/// The pages of the first-run setup, in order.
enum OnboardingStep: Int, CaseIterable {
    case welcome, screenRecording, shortcuts, permissions, preferences, done

    var previous: OnboardingStep? { OnboardingStep(rawValue: rawValue - 1) }
    var next: OnboardingStep? { OnboardingStep(rawValue: rawValue + 1) }
}

/// First-run setup. The step is saved in `Pref.onboardingStep`, so a relaunch (needed after turning on
/// Screen Recording) resumes where the user was.
@MainActor
enum OnboardingWindow {
    static func show() {
        placeStep()
        WindowPresenter.shared.show("onboarding", title: "Welcome to Screenme", size: OnboardingView.size,
                                    style: [.titled, .closable, .fullSizeContentView]) {
            OnboardingView()
        }
    }

    /// Before setup is done, resume the saved step (never past a missing Screen Recording grant).
    /// After setup, jump to the first step that needs attention.
    private static func placeStep() {
        Permissions.shared.refresh()
        let shortcuts = ShortcutsModel.shared
        shortcuts.refresh()
        let screenRecording = Permission.screenRecording.isGranted
        var step = Prefs[Pref.onboardingStep]
        if Prefs[Pref.onboardingDone] {
            if !screenRecording {
                step = .screenRecording
            } else if shortcuts.system.macOSOwnsScreenshotShortcuts || !HotKeyCenter.shared.conflicts.isEmpty {
                step = .shortcuts
            } else {
                step = .welcome
            }
        } else if !screenRecording && step != .welcome {
            step = .screenRecording
        }
        Prefs[Pref.onboardingStep] = step
    }
}

struct OnboardingView: View {
    @AppStorage(Pref.onboardingStep.name) private var step = Pref.onboardingStep.defaultValue
    @ObservedObject private var permissions = Permissions.shared
    @State private var forward = true

    static let size = CGSize(width: 460, height: 640)

    private var isWelcome: Bool { step == .welcome }

    private var canContinue: Bool {
        step == .screenRecording ? permissions.isGranted(.screenRecording) : true
    }

    private var primaryTitle: String {
        switch step {
        case .welcome: "Get Started"
        case .permissions: [Permission.microphone, .camera, .accessibility].contains(where: permissions.isGranted) ? "Continue" : "Skip for Now"
        case .done: "Start Using Screenme"
        case .screenRecording, .shortcuts, .preferences: "Continue"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Large on the first page, a small mark in the corner after it.
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: isWelcome ? 96 : 36, height: isWelcome ? 96 : 36)
                // The icon's own margin, so its edge lines up with the text.
                .padding(.leading, isWelcome ? -9 : -3)
                .padding(.top, isWelcome ? 56 : 28)
                .padding(.bottom, isWelcome ? Space.xxl : Space.xxxl)
                .accessibilityHidden(true)
            page
                .id(step)
                .transition(.asymmetric(
                    insertion: .offset(x: forward ? 24 : -24).combined(with: AnyTransition(.blurReplace)),
                    removal: .opacity.animation(.fade)
                ))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            footer
        }
        .padding(.horizontal, 36)
        .padding(.bottom, Space.xxxl)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Palette.panel.ignoresSafeArea())
    }

    @ViewBuilder
    private var page: some View {
        switch step {
        case .welcome: WelcomeStep()
        case .screenRecording: ScreenRecordingStep()
        case .shortcuts: ShortcutsStep()
        case .permissions: OptionalPermissionsStep()
        case .preferences: PreferencesStep()
        case .done: DoneStep()
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: Space.l) {
            if let previous = step.previous {
                GlassCapsuleButton(title: "Back", height: GlassMetrics.actionHeight) { go(previous) }
            }
            HStack(spacing: Space.s) {
                ForEach(OnboardingStep.allCases, id: \.self) { item in
                    Capsule()
                        .fill(item == step ? Palette.accent : Palette.strongHairline)
                        .frame(width: item == step ? 18 : 6, height: 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step.rawValue + 1) of \(OnboardingStep.allCases.count)")
            Spacer()
            GlassCapsuleButton(title: primaryTitle, height: GlassMetrics.actionHeight, isProminent: true) {
                if let next = step.next { go(next) } else { finish() }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!canContinue)
        }
        .padding(.top, Space.xl)
    }

    private func go(_ target: OnboardingStep) {
        forward = target.rawValue > step.rawValue
        withAnimation(.panelIfAllowed) { step = target }
    }

    private func finish() {
        Prefs[Pref.onboardingDone] = true
        Prefs[Pref.onboardingStep] = .welcome
        WindowPresenter.shared.close("onboarding")
    }
}

// MARK: - Shared page layout

/// A step's title, one line on why it is there, and its controls, all on one left edge.
struct StepPage<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(title).font(.system(size: 24, weight: .bold))
                Text(subtitle)
                    .foregroundStyle(Palette.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content
        }
    }
}

/// A rounded panel that holds a group of rows.
struct GroupCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) { content }
            .padding(Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.fill, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}
