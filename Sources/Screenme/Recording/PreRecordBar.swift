import AppKit
import AVFoundation
import Carbon.HIToolbox
import SwiftUI

/// What happens to a recording for an agent when it stops.
enum AgentDelivery {
    /// Annotate for AI: its report is copied and nothing opens.
    case copy
    /// Record for Agent: its tasks open for review, to send from there.
    case review
}

/// What a recording starts with. Whoever holds it owns the camera preview and the bar, both on screen.
@MainActor
struct RecordingSetup {
    let target: CaptureTarget
    let settings: RecordingSettings
    /// Nil for an ordinary recording.
    var agent: AgentDelivery?
    var webcam: WebcamBubble?
    /// The bar the user pressed Record in; nil when the recording starts without asking.
    var bar: RecordingBar?

    /// Annotate for AI: its own settings, no questions.
    static func annotating(_ target: CaptureTarget) -> RecordingSetup {
        RecordingSetup(target: target, settings: PreRecordUI.sanitized(RecordingSettings.saved.forAgent), agent: .copy)
    }

    /// What the bar would record with if the user pressed Record at once, for a recording started by a link:
    /// the saved settings and, when they ask for it, the camera bubble, already showing.
    static func saved(_ target: CaptureTarget) -> RecordingSetup {
        var settings = PreRecordUI.sanitized(.saved)
        let webcam = settings.webcam ? PreRecordUI.showWebcam(near: target, settings: settings) : nil
        if webcam == nil { settings.webcam = false }
        return RecordingSetup(target: target, settings: settings, webcam: webcam)
    }

    /// Shows the bar until the user records or cancels (nil). Picking another source there brings the bar back next
    /// to it; backing out of the picker keeps the one there was.
    static func ask(_ target: CaptureTarget) async -> RecordingSetup? {
        var target = target
        while true {
            switch await PreRecordUI(target: target).run() {
            case .record(let setup): return setup
            case .cancel: return nil
            case .pick(.screen): target = .display(screenToPick(after: target))
            case .pick(.window): target = await SelectionOverlay.select(.window)?.target ?? target
            case .pick(.area): target = await SelectionOverlay.select(.recording)?.target ?? target
            }
        }
    }

    /// The screen `target` is on, or the next one when it is a whole screen already.
    private static func screenToPick(after target: CaptureTarget) -> NSScreen {
        let current = Placement.screen(for: target)
        guard case .display = target, let index = NSScreen.screens.firstIndex(where: { $0.displayID == current.displayID }) else { return current }
        return NSScreen.screens[(index + 1) % NSScreen.screens.count]
    }
}

/// The compact bar shown next to the area before recording starts, with the camera preview and the dimming.
/// The user edits a copy of the recording settings; every change is saved for next time.
@MainActor
final class PreRecordUI: ObservableObject {
    @Published var settings = RecordingSettings.saved {
        didSet {
            settings.save()
            if settings.webcam != oldValue.webcam { setWebcam(settings.webcam) }
            if let webcam, webcam.size != settings.webcamSize { webcam.setSize(settings.webcamSize) }
        }
    }
    @Published private(set) var microphones: [AVCaptureDevice] = []
    @Published private(set) var cameras: [AVCaptureDevice] = []

    /// What the bar can record.
    enum Source: CaseIterable, Identifiable {
        case screen, window, area

        var id: Self { self }
        var title: String {
            switch self {
            case .screen: "Screen"
            case .window: "Window"
            case .area: "Area"
            }
        }
    }

    enum Outcome {
        case record(RecordingSetup)
        /// The user wants to record something else: pick it and show the bar again.
        case pick(Source)
        case cancel
    }

    private let target: CaptureTarget
    /// What `target` is, lit in the bar.
    var source: Source {
        switch target {
        case .display: .screen
        case .window: .window
        case .area: .area
        }
    }
    private var bar: RecordingBar?
    private var keyMonitor: Any?
    private var escape: TemporaryHotKey?
    private var continuation: CheckedContinuation<Outcome, Never>?
    /// The camera preview. The recording takes it over.
    private var webcam: WebcamBubble?

    init(target: CaptureTarget) {
        self.target = target
        refreshDevices()
        settings = Self.sanitized(settings)
    }

    /// `settings` with the microphone and camera off when their permission was revoked since last time.
    static func sanitized(_ settings: RecordingSettings) -> RecordingSettings {
        var settings = settings
        if settings.microphone, !Permission.microphone.isGranted { settings.microphone = false }
        if settings.webcam, !Permission.camera.isGranted { settings.webcam = false }
        return settings
    }

    /// The camera bubble next to the area, showing. Nil, with a toast, when there is no camera.
    static func showWebcam(near target: CaptureTarget, settings: RecordingSettings) -> WebcamBubble? {
        guard let bubble = WebcamBubble(near: target.cocoaFrame, size: settings.webcamSize, deviceID: settings.webcamID) else {
            Toast.show("No camera found", symbol: "video.slash.fill")
            return nil
        }
        bubble.show()
        return bubble
    }

    /// Shows the bar until the user records, picks another source or cancels. It stays up only for a recording.
    func run() async -> Outcome {
        let frame = target.cocoaFrame
        let screen = Placement.screen(for: target)

        let dimmer = AreaDimmer(area: frame, screen: screen)
        dimmer.show()

        let bar = RecordingBar(PreRecordBar(model: self,
                                            record: { [weak self] in self?.record() },
                                            recordForAgent: { [weak self] in self?.recordForAgent() },
                                            pick: { [weak self] in self?.finish(.pick($0)) },
                                            cancel: { [weak self] in self?.finish(.cancel) }),
                               near: frame, on: screen, takesKeyboard: true)
        self.bar = bar
        FocusKeeper.activateSelf()

        installKeyMonitors()
        setWebcam(settings.webcam)

        let outcome = await withCheckedContinuation { continuation = $0 }
        removeKeyMonitors()
        dimmer.close()
        webcam?.onResize = nil
        if case .record = outcome {
            bar.settle()
        } else {
            bar.close()
            webcam?.close()
        }
        self.bar = nil
        webcam = nil
        return outcome
    }

    func refreshDevices() {
        microphones = InputDevices.microphones()
        cameras = InputDevices.cameras()
    }

    var microphoneName: String {
        microphones.first { $0.uniqueID == settings.microphoneID }?.localizedName ?? "System Default"
    }

    func toggleMicrophone() {
        if settings.microphone {
            settings.microphone = false
            return
        }
        Task {
            if await Permission.microphone.ensure() { settings.microphone = true }
        }
    }

    func toggleWebcam() {
        if settings.webcam {
            settings.webcam = false
            return
        }
        Task {
            if await Permission.camera.ensure() { settings.webcam = true }
        }
    }

    func selectMicrophone(_ id: String) {
        settings.microphoneID = id
        if !settings.microphone { toggleMicrophone() }
    }

    func setKeystrokes(_ on: Bool) {
        settings.showKeystrokes = on
        if on, !Permission.accessibility.isGranted { Permission.accessibility.request() }
    }

    private func record() {
        finish(.record(RecordingSetup(target: target, settings: settings, webcam: webcam, bar: bar)))
    }

    /// Records what the bar shows for an agent, without the camera. Without the microphone the tasks have no words.
    private func recordForAgent() {
        Task {
            _ = await Permission.microphone.ensure()
            // The bar is in front now: the app that was is the one with the first window under it.
            if let window = OnScreenWindow.others().first, let browser = NSRunningApplication(processIdentifier: window.pid)?.bundleIdentifier,
               BrowserPage.isBrowser(browser) {
                _ = await BrowserPage.isAllowed(in: browser, asking: true)
            }
            guard continuation != nil else { return }
            webcam?.close()
            webcam = nil
            finish(.record(RecordingSetup(target: target, settings: Self.sanitized(settings.forAgent), agent: .review, bar: bar)))
        }
    }

    private func finish(_ outcome: Outcome) {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(returning: outcome)
    }

    /// Opens or closes the camera preview while the bar is up.
    private func setWebcam(_ on: Bool) {
        guard bar != nil else { return }
        if on, webcam == nil {
            guard Permission.camera.isGranted else { return }
            if let bubble = Self.showWebcam(near: target, settings: settings) {
                bubble.onResize = { [weak self] size in self?.settings.webcamSize = size }
                webcam = bubble
            } else {
                settings.webcam = false
            }
        } else if !on {
            webcam?.close()
            webcam = nil
        }
    }

    /// Return records while the bar has focus. Esc cancels from anywhere, even after a click into another app.
    private func installKeyMonitors() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            switch Int(event.keyCode) {
            case kVK_Return, kVK_ANSI_KeypadEnter: record()
            // Reaches here only when the Esc hot key could not be registered (another app holds Esc).
            case kVK_Escape: finish(.cancel)
            default: return event
            }
            return nil
        }
        escape = HotKeyCenter.shared.registerTemporary(keyCode: UInt32(kVK_Escape)) { [weak self] in self?.finish(.cancel) }
    }

    private func removeKeyMonitors() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        HotKeyCenter.shared.unregisterTemporary(escape)
        escape = nil
    }
}

// MARK: - View

private struct PreRecordBar: View {
    @ObservedObject var model: PreRecordUI
    let record: () -> Void
    let recordForAgent: () -> Void
    let pick: (PreRecordUI.Source) -> Void
    let cancel: () -> Void

    private var settings: RecordingSettings { model.settings }
    private var audioAvailable: Bool { settings.profile.capturesAudio }

    var body: some View {
        HStack(spacing: 4) {
            SymbolButton("Cancel (Esc)", symbol: "xmark", help: "Closes this bar without recording.", style: .bar(), action: cancel)
            BarDivider()
            BarSwitch(options: PreRecordUI.Source.allCases.map { ($0.title, $0) }, selection: model.source, repicks: true, select: pick)
                .help(title: "What to record", "Pick a screen, a window or an area. The bar comes back when you have. Click the lit one to pick again.")
            BarDivider()
            BarSwitch(options: [("Video", RecordingFormat.video), ("GIF", .gif)], selection: settings.format) { model.settings.format = $0 }
            BarDivider()
            HStack(spacing: 0) {
                SymbolButton("Microphone: \(settings.microphone ? model.microphoneName : "off")",
                             symbol: settings.microphone ? "mic.fill" : "mic.slash.fill", help: "Records your voice with the video.",
                             style: .bar(active: settings.microphone && audioAvailable)) { model.toggleMicrophone() }
                microphoneMenu
            }
            .opacity(audioAvailable ? 1 : 0.35)
            .disabled(!audioAvailable)
            SymbolButton("System audio: \(settings.systemAudio ? "on" : "off")",
                         symbol: settings.systemAudio ? "speaker.wave.2.fill" : "speaker.slash.fill",
                         help: "Records the sound your Mac plays, like a video or a call.",
                         style: .bar(active: settings.systemAudio && audioAvailable)) { model.settings.systemAudio.toggle() }
                .opacity(audioAvailable ? 1 : 0.35)
                .disabled(!audioAvailable)
            HStack(spacing: 0) {
                SymbolButton("Camera: \(settings.webcam ? "on" : "off")", symbol: settings.webcam ? "video.fill" : "video.slash.fill",
                             help: "Shows your face in a bubble you can move and resize; it is part of the video.",
                             style: .bar(active: settings.webcam)) { model.toggleWebcam() }
                cameraMenu
            }
            optionsMenu
            BarDivider()
            RecordForAgentButton(action: recordForAgent)
            RecordButton(action: record)
        }
        .padding(Space.m)
        .onAppear { model.refreshDevices() }
    }

    private var microphoneMenu: some View {
        Menu {
            Picker("Microphone", selection: Binding(get: { settings.microphoneID }, set: { model.selectMicrophone($0) })) {
                Text("System Default").tag("")
                ForEach(model.microphones, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
            }
            .pickerStyle(.inline)
        } label: {
            ChevronLabel()
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .help(title: "Choose microphone", "Pick which microphone records your voice.")
    }

    private var cameraMenu: some View {
        Menu {
            Picker("Size", selection: $model.settings.webcamSize) {
                ForEach(WebcamSize.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            if !model.cameras.isEmpty {
                Divider()
                Picker("Camera", selection: $model.settings.webcamID) {
                    Text("Default Camera").tag("")
                    ForEach(model.cameras, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                }
                .pickerStyle(.inline)
            }
        } label: {
            ChevronLabel()
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .help(title: "Camera", "Pick the bubble size and which camera to use.")
    }

    private var optionsMenu: some View {
        Menu {
            Toggle("Show Cursor", isOn: $model.settings.showCursor)
            Toggle("Highlight Clicks", isOn: $model.settings.highlightClicks)
            Toggle("Show Keystrokes", isOn: Binding(get: { settings.showKeystrokes }, set: { model.setKeystrokes($0) }))
            if settings.showKeystrokes, !Permission.accessibility.isGranted {
                Text("Keystrokes need Accessibility access")
            }
            Divider()
            Toggle("Hide Desktop Icons", isOn: $model.settings.hideDesktopIcons)
            Toggle("Hide Notifications", isOn: $model.settings.hideNotifications)
            Picker("Countdown", selection: $model.settings.countdown) {
                Text("No Countdown").tag(0)
                Text("3 Seconds").tag(3)
                Text("5 Seconds").tag(5)
                Text("10 Seconds").tag(10)
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.label)
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .help(title: "Options", "Cursor, click highlights, keystrokes, hidden icons and notifications, countdown.")
    }
}

private struct ChevronLabel: View {
    var body: some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(Palette.secondaryLabel)
            .frame(width: 14, height: 34)
            .contentShape(Rectangle())
    }
}

/// A few titles in one capsule with the chosen one lit. Clicking the chosen one does nothing unless it `repicks`.
private struct BarSwitch<Value: Hashable>: View {
    let options: [(title: String, value: Value)]
    let selection: Value
    var repicks = false
    let select: (Value) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let selected = option.value == selection
                Button { if repicks || !selected { select(option.value) } } label: {
                    Text(option.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(selected ? Palette.label : Palette.secondaryLabel)
                        .padding(.horizontal, Space.l).padding(.vertical, Space.s)
                        .background(Capsule().fill(selected ? Palette.selectedFill : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(Palette.fill))
        .animation(.hover, value: selection)
    }
}

private struct RecordForAgentButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label("For Agent", systemImage: "sparkles")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.label)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Capsule().fill(hovering ? Palette.selectedFill : Palette.fill))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("Record for Agent")
        .help(title: "Record for Agent", "Say what you want changed while you point at it. When you stop, it becomes a list of tasks to check and send to Claude Code, Codex or Cursor.")
    }
}

private struct RecordButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Circle().fill(.white).frame(width: 8, height: 8)
                Text("Record").font(.system(size: 13, weight: .semibold))
                Image(systemName: "return")
                    .font(.system(size: 10, weight: .semibold))
                    .opacity(0.7)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(Capsule().fill(Palette.record.opacity(hovering ? 1 : 0.92)))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title: "Record (Return)", "Starts recording the selected area, after the countdown if one is set.")
    }
}
