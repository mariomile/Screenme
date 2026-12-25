import AppKit
import SwiftUI

/// First-run setup. The step is saved in `Pref.onboardingStep`, so a relaunch (needed after turning on
/// Screen Recording) resumes where the user was.
@MainActor
enum OnboardingWindow {
    static let stepCount = 6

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
                step = 1
            } else if shortcuts.system.macOSOwnsScreenshotShortcuts || !HotKeyCenter.shared.conflicts.isEmpty {
                step = 2
            } else {
                step = 0
            }
        } else if !screenRecording && step > 1 {
            step = 1
        }
        Prefs[Pref.onboardingStep] = min(max(step, 0), stepCount - 1)
    }
}

struct OnboardingView: View {
    @AppStorage(Pref.onboardingStep.name) private var storedStep = Pref.onboardingStep.defaultValue
    @ObservedObject private var permissions = Permissions.shared
    @State private var forward = true

    static let size = CGSize(width: 460, height: 640)

    private var step: Int { min(max(storedStep, 0), OnboardingWindow.stepCount - 1) }
    private var isLast: Bool { step == OnboardingWindow.stepCount - 1 }

    private var canContinue: Bool {
        step == 1 ? permissions.isGranted(.screenRecording) : true
    }

    private var primaryTitle: String {
        switch step {
        case 0: "Get Started"
        case 3: [Permission.microphone, .camera, .accessibility].contains(where: permissions.isGranted) ? "Continue" : "Skip for Now"
        case OnboardingWindow.stepCount - 1: "Start Using Screenme"
        default: "Continue"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Large on the first page, a small mark in the corner after it.
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: step == 0 ? 96 : 36, height: step == 0 ? 96 : 36)
                // The icon's own margin, so its edge lines up with the text.
                .padding(.leading, step == 0 ? -9 : -3)
                .padding(.top, step == 0 ? 56 : 28)
                .padding(.bottom, step == 0 ? Space.xxl : Space.xxxl)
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
        case 0: WelcomeStep()
        case 1: ScreenRecordingStep()
        case 2: ShortcutsStep()
        case 3: OptionalPermissionsStep()
        case 4: PreferencesStep()
        default: DoneStep()
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: Space.l) {
            if step > 0 {
                GlassCapsuleButton(title: "Back", height: GlassMetrics.actionHeight) { go(step - 1) }
            }
            HStack(spacing: Space.s) {
                ForEach(0..<OnboardingWindow.stepCount, id: \.self) { index in
                    Capsule()
                        .fill(index == step ? Palette.accent : Palette.strongHairline)
                        .frame(width: index == step ? 18 : 6, height: 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step + 1) of \(OnboardingWindow.stepCount)")
            Spacer()
            GlassCapsuleButton(title: primaryTitle, height: GlassMetrics.actionHeight, isProminent: true) {
                if isLast { finish() } else { go(step + 1) }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!canContinue)
        }
        .padding(.top, Space.xl)
    }

    private func go(_ target: Int) {
        let clamped = min(max(target, 0), OnboardingWindow.stepCount - 1)
        forward = clamped > step
        withAnimation(.panelIfAllowed) { storedStep = clamped }
    }

    private func finish() {
        Prefs[Pref.onboardingDone] = true
        Prefs[Pref.onboardingStep] = 0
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
