import AppKit
import AVFoundation
import Carbon.HIToolbox
import ScreenCaptureKit

/// Screen recording: pre-record bar, countdown, capture with pause, and the controls around it.
///
/// `start` returns once recording has begun (or the user cancelled). `stop` finishes the file and
/// returns it; the coordinator then runs the after-capture actions.
@MainActor
final class RecordingController {
    static let shared = RecordingController()

    private enum Phase {
        case idle
        /// Pre-record bar, countdown, starting the stream.
        case preparing
        case running(Session)
        /// Stopping, discarding or restarting. The controls do nothing until it is over.
        case transitioning(Session)
    }

    private var phase = Phase.idle {
        didSet {
            if AppState.shared.isRecording != isRecording { AppState.shared.isRecording = isRecording }
        }
    }

    var isRecording: Bool {
        switch phase {
        case .running, .transitioning: true
        case .idle, .preparing: false
        }
    }

    /// True during an Annotate for AI recording, whose stop makes the report.
    var isAnnotating: Bool {
        switch phase {
        case .running(let session), .transitioning(let session): session.annotating
        case .idle, .preparing: false
        }
    }

    /// A restart in progress. Stop waits for it, so pressing Stop right after Restart still stops.
    private var restarting: Task<Void, Never>?

    private var running: Session? {
        if case .running(let session) = phase { return session }
        return nil
    }

    private init() {}

    // MARK: Start

    /// Only `CaptureCoordinator` calls this, inside its busy window, so there is never a second start.
    /// `usingSavedSettings` (a `screenme://` link) skips the pre-record bar and records with the saved settings.
    /// `annotating` (Annotate for AI) skips it too, with `RecordingSettings.annotating`.
    func start(_ target: CaptureTarget, usingSavedSettings: Bool = false, annotating: Bool = false) async throws {
        guard case .idle = phase else { return }
        phase = .preparing
        // The pre-record bar activates Screenme to receive Return and Esc; the user's app gets focus back after.
        let previousApp = FocusKeeper.frontmostExternal()
        var session: Session?
        defer {
            if case .preparing = phase {
                await session?.tearDown(keep: false)
                await FocusKeeper.restore(previousApp)
                phase = .idle
            }
        }

        var target = target
        let settings: RecordingSettings
        let webcam: WebcamBubble?
        var bar: RecordingBar?
        if annotating {
            (settings, webcam) = (PreRecordUI.sanitized(.annotating), nil)
        } else if usingSavedSettings {
            (settings, webcam) = PreRecordUI.savedChoice(for: target)
        } else {
            guard let choice = await askInBar(&target) else { return }
            (settings, webcam, bar) = choice
        }
        let preparing = Session(target: target, settings: settings, webcam: webcam, bar: bar, annotating: annotating)
        session = preparing

        await preparing.hideDesktopIcons()
        if settings.countdown > 0 {
            guard await Countdown.run(seconds: settings.countdown, around: target.cocoaFrame) else { return }
        }

        // Capture with the user's app in front, so it records as active and keeps the keyboard.
        await FocusKeeper.restore(previousApp)
        try await preparing.begin()
        phase = .running(preparing)
        if Prefs[Pref.playSounds] { NSSound(named: "Pop")?.play() }
    }

    /// Shows the pre-record bar until the user records or cancels. Picking another source there changes `target` and
    /// brings the bar back next to it; backing out of the picker keeps the one there was.
    private func askInBar(_ target: inout CaptureTarget) async -> (RecordingSettings, WebcamBubble?, RecordingBar)? {
        while true {
            switch await PreRecordUI(target: target).run() {
            case .record(let settings, let webcam, let bar): return (settings, webcam, bar)
            case .cancel: return nil
            case .pick(.screen): target = .display(screenToPick(after: target))
            case .pick(.window): target = await SelectionOverlay.select(.window)?.target ?? target
            case .pick(.area): target = await SelectionOverlay.select(.recording)?.target ?? target
            }
        }
    }

    /// The screen `target` is on, or the next one when it is a whole screen already.
    private func screenToPick(after target: CaptureTarget) -> NSScreen {
        let current = Placement.screen(for: target)
        guard case .display = target, let index = NSScreen.screens.firstIndex(where: { $0.displayID == current.displayID }) else { return current }
        return NSScreen.screens[(index + 1) % NSScreen.screens.count]
    }

    // MARK: Stop

    /// Stops, finishes the file and returns it. Returns nil when nothing was recorded or it was discarded.
    func stop() async -> CaptureItem? {
        if let restarting { await restarting.value }
        guard let session = takeRunning() else { return nil }
        let size = session.size
        // The app and window as the recording stops: the file is finished and maybe rendered after, while the user moves on.
        let context = CaptureContexts.context(of: session.target)
        guard let url = await end(session, keep: true) else { return nil }
        return await finalize(url, size: size, context: context, session: session)
    }

    /// What the stopped recording `video` becomes: a GIF for a GIF recording, the cursor drawn in for a Smooth cursor
    /// one (the raw file kept as its source), else the recording itself, also when that work fails (with the error
    /// shown). The final file gets `context`, read when the recording stopped, and, for a video, the events, for Report for AI.
    private func finalize(_ video: URL, size: CGSize, context: CaptureContext, session: Session) async -> CaptureItem {
        var item = CaptureItem(url: video, kind: .video)
        var events = session.recordedEvents
        if let render = StopRender.choose(for: session.settings, defaults: VideoEditorDefaults.saved, hasEvents: events != nil) {
            let toast = Toast.progress(render.title)
            defer { toast.finish() }
            let progress = VideoOutput.onMain { toast.update($0) }
            do {
                switch render {
                case .gif(let spec):
                    item = try await VideoOutput.render(video, source: VideoSource(size: size, events: events), edit: VideoEdit(),
                                                        spec: spec, progress: progress)
                    try? FileManager.default.removeItem(at: video)
                case .cursor(let style, let spec):
                    if let recorded = events {
                        (item, events) = try await BakedCursor.render(video, size: size, events: recorded, style: style, spec: spec,
                                                                      progress: progress)
                    }
                }
            } catch {
                CaptureCoordinator.shared.report(error)
            }
        }
        CaptureContexts.record(context, for: item.url)
        if item.kind == .video, let events { RecordingEvents.record(events, for: item.url) }
        return item
    }

    /// Moves the running session into a transition, so no other control can act on it meanwhile.
    private func takeRunning() -> Session? {
        guard let session = running else { return nil }
        phase = .transitioning(session)
        return session
    }

    /// The one way a recording ends: stop, discard, a failed restart. Releases everything the session holds,
    /// keeps or deletes the file, and goes back to idle.
    private func end(_ session: Session, keep: Bool) async -> URL? {
        let url = await session.tearDown(keep: keep)
        phase = .idle
        return url
    }

    // MARK: Controls

    fileprivate func togglePause() {
        guard let session = running else { return }
        session.setPaused(!session.clock.isPaused)
    }

    fileprivate func toggleDrawing() {
        guard let session = running else { return }
        session.setDrawing(!session.drawing.isOn)
    }

    /// The Annotate for AI shortcut went down (`on`) or up. `keep` false throws the drawing away.
    func setPen(_ on: Bool, keep: Bool = true) {
        running?.setPen(on, keep: keep)
    }

    /// Throws the current take away and starts again with the same settings, without a countdown.
    fileprivate func restart() async {
        guard let session = takeRunning() else { return }
        let task = Task {
            do {
                try await session.restart()
                phase = .running(session)
            } catch {
                _ = await end(session, keep: false)
                CaptureCoordinator.shared.report(error)
            }
        }
        restarting = task
        await task.value
        restarting = nil
    }

    fileprivate func confirmDiscard() {
        guard let session = running else { return }
        // The recording waits while the question is open, and the overlay must not catch the clicks meant for it.
        let wasPaused = session.clock.isPaused
        session.setPaused(true)
        session.setDrawing(false)

        let alert = NSAlert()
        alert.messageText = "Discard this recording?"
        alert.informativeText = "The recording will be deleted. This can't be undone."
        alert.addButton(withTitle: "Discard")
        alert.addButton(withTitle: "Keep Recording")
        alert.buttons[0].hasDestructiveAction = true
        FocusKeeper.activateSelf()
        let discard = alert.runModal() == .alertFirstButtonReturn

        guard running === session else { return }
        if discard {
            _ = takeRunning()
            Task { _ = await end(session, keep: false) }
        } else {
            session.setPaused(wasPaused)
        }
    }

    /// The stream stopped or the writer failed: stop the way the user would, which keeps what was recorded
    /// when the file is still good, and tell them. Stopping from the macOS menu bar is not an error.
    fileprivate func recorderFailed(_ error: Error) async {
        guard running != nil else { return }
        await CaptureCoordinator.shared.stopRecording()
        if (error as? SCStreamError)?.code == .userStopped { return }
        CaptureCoordinator.shared.report(error)
    }
}

/// What a stopped recording is rendered into before it is delivered. Nil from `choose` when it stays as it was filmed.
enum StopRender: Equatable {
    /// A GIF recording, converted with the video editor's GIF settings.
    case gif(ExportSpec)
    /// A Smooth cursor recording whose cursor is shown, the cursor drawn in `style`, at full size and quality in the
    /// editor's codec, with its sound.
    case cursor(CursorStyle, ExportSpec)

    static func choose(for settings: RecordingSettings, defaults: VideoEditorDefaults, hasEvents: Bool) -> StopRender? {
        if settings.format == .gif { return .gif(defaults.gif) }
        guard settings.rendersCursorLater, defaults.cursor.show, hasEvents else { return nil }
        return .cursor(defaults.cursor, .mp4(codec: defaults.codec, quality: .high, resolution: .original, mute: false))
    }

    /// The progress toast while it renders.
    var title: String {
        switch self {
        case .gif: "Creating GIF"
        case .cursor: "Adding the cursor"
        }
    }
}

/// One recording and everything it holds, acquired in order. `tearDown` releases all of it.
@MainActor
private final class Session {
    let target: CaptureTarget
    let settings: RecordingSettings
    let annotating: Bool
    let clock = RecordingClock()
    let drawing = LiveDrawing()
    private var webcam: WebcamBubble?
    private var hidIcons = false
    private var effects: RecordingEffects?
    private var watermark: WatermarkOverlay?
    private var recorder: StreamRecorder?
    private var outline: RecordingOutline?
    /// Handed over by the setup, or opened when the recording starts without one.
    private var bar: RecordingBar?
    private var events: RecordingEventRecorder?
    private var palette: DrawPalette?
    private var drawKey: TemporaryHotKey?
    private var escapeKey: TemporaryHotKey?
    /// Whether the effects overlay is in the picture. A window recording films the window itself, which follows it
    /// when it moves and keeps its shadow setting, until the overlay is needed: from the first Draw on.
    private var filmsEffects = false
    private var penTurnedDrawingOn = false

    init(target: CaptureTarget, settings: RecordingSettings, webcam: WebcamBubble?, bar: RecordingBar?, annotating: Bool) {
        self.target = target
        self.settings = settings
        self.webcam = webcam
        self.bar = bar
        self.annotating = annotating
    }

    /// The pixel size of the recording.
    var size: CGSize {
        guard let setup = recorder?.setup else { return .zero }
        return CGSize(width: setup.width, height: setup.height)
    }

    /// Hides the desktop icons for the duration when the settings ask for it.
    func hideDesktopIcons() async {
        guard settings.hideDesktopIcons else { return }
        // A countdown gives the covers time to fade in.
        hidIcons = await DesktopIcons.hideForCapture(settle: settings.countdown == 0)
    }

    /// Puts up the filmed overlays, starts capturing, then shows the outline and the controls.
    func begin() async throws {
        let frame = target.cocoaFrame
        if settings.showKeystrokes && !Permission.accessibility.isGranted {
            Toast.show("Keystrokes need Accessibility access", symbol: "keyboard", duration: 3)
        }
        let showKeys = settings.showKeystrokes && Permission.accessibility.isGranted
        // Always there, because live drawings are drawn in it, but filmed from the start only when it shows something.
        let overlay = RecordingEffects(frame: frame, highlightClicks: settings.highlightClicks, showKeystrokes: showKeys, drawing: drawing)
        overlay.show()
        effects = overlay
        let isWindow = if case .window = target { true } else { false }
        filmsEffects = !isWindow || settings.highlightClicks || showKeys

        watermark = WatermarkOverlay(frame: frame)
        watermark?.show()

        let overlays: [NSWindow] = [filmsEffects ? overlay.panel : nil, webcam?.panel, watermark?.panel].compactMap { $0 }
        // Let the window server register the overlay windows before ScreenCaptureKit looks for them.
        if !overlays.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
        recorder = try await makeRecorder(CaptureSetup.make(for: target, settings: settings, overlays: overlays))
        effects?.start()
        let events = RecordingEventRecorder(area: frame, recordsWindows: !isWindow, cursorless: settings.rendersCursorLater,
                                            time: Self.clock(of: recorder))
        events.start()
        self.events = events
        effects?.record(to: events)

        let insideFrame = if case .display = target { true } else { false }
        let outline = RecordingOutline(frame: frame, insideFrame: insideFrame)
        outline.show()
        self.outline = outline

        // The clock exists since the pre-record bar closed; the recording starts now.
        clock.reset()
        let controller = RecordingController.shared
        let controls = RecordingControls(clock: clock, drawing: drawing,
                                         togglePause: { controller.togglePause() },
                                         stop: { Task { await CaptureCoordinator.shared.stopRecording() } },
                                         toggleDraw: { controller.toggleDrawing() },
                                         restart: { Task { await controller.restart() } },
                                         discard: { controller.confirmDiscard() })
        if let bar {
            bar.turn(into: controls)
        } else {
            bar = RecordingBar(controls, near: frame, on: Placement.screen(for: target))
        }
        drawKey = HotKeyCenter.shared.registerTemporary(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(cmdKey | optionKey)) {
            controller.toggleDrawing()
        }
    }

    /// What happened during the recording, for Report for AI, with the cursor track for the video editor.
    var recordedEvents: RecordingEvents? { events?.recorded }

    /// The video time of `recorder`, nil while it is paused or gone. A restart makes a new recorder, so a new clock.
    private static func clock(of recorder: StreamRecorder?) -> @Sendable () -> Double? {
        { [weak recorder] in recorder?.videoTime() }
    }

    /// Draw mode: the overlay takes the mouse, the palette shows, and Esc leaves it.
    func setDrawing(_ on: Bool) {
        guard drawing.isOn != on else { return }
        drawing.isOn = on
        effects?.setDrawing(on)
        if on && !filmsEffects { Task { await filmEffects() } }
        if on {
            let palette = DrawPalette(drawing: drawing, near: bar?.frame ?? target.cocoaFrame,
                                      clear: { [weak self] in self?.effects?.clearDrawings() },
                                      done: { [weak self] in self?.setDrawing(false) })
            palette.show()
            self.palette = palette
            escapeKey = HotKeyCenter.shared.registerTemporary(keyCode: UInt32(kVK_Escape)) { [weak self] in self?.setDrawing(false) }
        } else {
            palette?.close()
            palette = nil
            HotKeyCenter.shared.unregisterTemporary(escapeKey)
            escapeKey = nil
        }
    }

    /// The pen draws wherever the pointer goes, without a button, until it is lifted. Draw mode is on meanwhile,
    /// without its palette; when the user had it on already, it stays on.
    func setPen(_ on: Bool, keep: Bool) {
        guard let effects, drawing.penIsDown != on else { return }
        if on {
            penTurnedDrawingOn = !drawing.isOn
            drawing.isOn = true
            effects.setDrawing(true)
            if !filmsEffects { Task { await filmEffects() } }
        }
        effects.setPen(on, keep: keep)
        if !on, penTurnedDrawingOn {
            penTurnedDrawingOn = false
            setDrawing(false)
        }
    }

    /// Starts filming the effects overlay in a window recording, from the window's display, so drawings show.
    /// The overlay first moves onto the window in case it moved since the start.
    private func filmEffects() async {
        guard !filmsEffects, let recorder, let effects else { return }
        filmsEffects = true
        do {
            if case .window(let picked) = target,
               let current = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                .windows.first(where: { $0.windowID == picked.windowID }) {
                effects.move(to: current.frame.cocoaFlipped)
            }
            let overlays: [NSWindow] = [effects.panel, webcam?.panel, watermark?.panel].compactMap { $0 }
            try await recorder.film(CaptureSetup.make(for: target, settings: settings, overlays: overlays))
        } catch {
            filmsEffects = false
            Toast.show("Drawings cannot be filmed in this recording", symbol: "exclamationmark.triangle.fill")
        }
    }

    /// A recorder for `setup`, already capturing.
    private func makeRecorder(_ setup: CaptureSetup) async throws -> StreamRecorder {
        let recorder = StreamRecorder(url: Storage.newURL(extension: "mp4"), setup: setup, quality: settings.quality)
        recorder.onFailure = { error in
            Task { @MainActor in await RecordingController.shared.recorderFailed(error) }
        }
        try await recorder.start()
        return recorder
    }

    func setPaused(_ paused: Bool) {
        guard let recorder, clock.isPaused != paused else { return }
        if paused {
            recorder.pause()
            clock.pause()
        } else {
            recorder.resume()
            clock.resume()
        }
        outline?.setPaused(paused)
    }

    /// Throws the current take away and starts a new one with the same setup.
    func restart() async throws {
        guard let previous = recorder else { return }
        recorder = nil
        _ = await previous.finish(discard: true)
        recorder = try await makeRecorder(previous.setup)
        clock.reset()
        outline?.setPaused(false)
        events?.restart(time: Self.clock(of: recorder))
        effects?.restart()
    }

    /// Releases everything, newest first. The controls go at once; the filmed overlays stay until the recorder
    /// has stopped, so the last frames still show them. Returns the file when `keep` is set and something was recorded.
    @discardableResult
    func tearDown(keep: Bool) async -> URL? {
        setPen(false, keep: true)
        setDrawing(false)
        HotKeyCenter.shared.unregisterTemporary(drawKey)
        drawKey = nil
        events?.stop()
        bar?.close()
        bar = nil
        outline?.close()
        outline = nil
        let recorder = self.recorder
        self.recorder = nil
        let url = await recorder?.finish(discard: !keep)
        effects?.stop()
        effects = nil
        watermark?.close()
        watermark = nil
        webcam?.close()
        webcam = nil
        if hidIcons { DesktopIcons.setHidden(false) }
        hidIcons = false
        return url
    }
}
