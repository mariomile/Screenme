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

    /// What the stop of the current recording does with it, when it is one for an agent.
    var agentDelivery: AgentDelivery? {
        switch phase {
        case .running(let session), .transitioning(let session): session.agent
        case .idle, .preparing: nil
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
    /// `annotating` (Annotate for AI) skips it too, with `RecordingSettings.forAgent`.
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

        let setup: RecordingSetup
        if annotating {
            setup = .annotating(target)
        } else if usingSavedSettings {
            setup = .saved(target)
        } else {
            guard let asked = await RecordingSetup.ask(target) else { return }
            setup = asked
        }
        let preparing = Session(setup)
        session = preparing

        await preparing.hideDesktopIcons()
        if setup.settings.countdown > 0 {
            guard await Countdown.run(seconds: setup.settings.countdown, around: setup.target.cocoaFrame) else { return }
        }

        // Capture with the user's app in front, so it records as active and keeps the keyboard.
        await FocusKeeper.restore(previousApp)
        try await preparing.begin()
        phase = .running(preparing)
        if Prefs[Pref.playSounds] { NSSound(named: "Pop")?.play() }
    }

    // MARK: Stop

    /// Stops, finishes the file and returns it. Returns nil when nothing was recorded or it was discarded.
    func stop() async -> CaptureItem? {
        if let restarting { await restarting.value }
        guard let session = takeRunning() else { return nil }
        let size = session.size
        // The app and window as the recording stops: the file is finished and maybe rendered after, while the user moves on.
        let context = CaptureContexts.context(of: session.target)
        guard let folder = await end(session, keep: true) else { return nil }
        return await finalize(folder, size: size, context: context, session: session)
    }

    /// What the stopped recording in `folder` becomes: a GIF for a GIF recording, the cursor drawn in for a Smooth cursor
    /// one (the raw file kept as its source), else the recording itself, also when that work fails (with the error
    /// shown). Until the final file is there the folder keeps its video, so a quit meanwhile loses nothing. The final file
    /// gets `context`, read when the recording stopped, and, for a video, the events, for Report for AI.
    private func finalize(_ folder: RecordingFolder, size: CGSize, context: CaptureContext, session: Session) async -> CaptureItem? {
        await folder.completeManifest()
        var events = session.recordedEvents
        var rendered: CaptureItem?
        if let render = StopRender.choose(for: session.settings, defaults: VideoEditorDefaults.saved, hasEvents: events != nil) {
            let toast = Toast.progress(render.title)
            defer { toast.finish() }
            let progress = VideoOutput.onMain { toast.update($0) }
            do {
                switch render {
                case .gif(let spec):
                    rendered = try await VideoOutput.render(folder.video, source: VideoSource(size: size, events: events), edit: VideoEdit(),
                                                            spec: spec, progress: progress)
                    folder.remove()
                case .cursor(let style, let spec):
                    if let recorded = events {
                        let baked = try await BakedCursor.render(folder.video, size: size, events: recorded, style: style, spec: spec,
                                                                 progress: progress)
                        folder.follow(baked.item.url)
                        (rendered, events) = (baked.item, baked.events)
                    }
                }
            } catch {
                CaptureCoordinator.shared.report(error)
            }
        }
        if rendered == nil {
            do { try folder.deliver() } catch {
                CaptureCoordinator.shared.report(error)
                return nil
            }
        }
        var item = rendered ?? CaptureItem(url: folder.capture, kind: .video)
        item.source = context.source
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
    private func end(_ session: Session, keep: Bool) async -> RecordingFolder? {
        let folder = await session.tearDown(keep: keep)
        phase = .idle
        return folder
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

    fileprivate func togglePencil() { running?.togglePencil() }

    fileprivate func togglePointing() { running?.togglePointing() }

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
    let agent: AgentDelivery?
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
    /// Writes the events down every few seconds, for a crash.
    private var eventSaver: Timer?
    /// The last save, waited for before the folder is finished or goes.
    private var saving: Task<Void, Never>?
    private var palette: DrawPalette?
    private var drawKey: TemporaryHotKey?
    private var escapeKey: TemporaryHotKey?
    /// Whether the effects overlay is in the picture. A window recording films the window itself, which follows it
    /// when it moves and keeps its shadow setting, until the overlay is needed: from the first Draw on.
    private var filmsEffects = false
    private var penTurnedDrawingOn = false
    /// What was pointed at, in small pictures on the bar. Only in a recording for an agent.
    private let pointed: PointedShots?

    init(_ setup: RecordingSetup) {
        target = setup.target
        settings = setup.settings
        webcam = setup.webcam
        bar = setup.bar
        agent = setup.agent
        pointed = setup.agent.map { _ in PointedShots() }
    }

    /// The pixel size of the recording.
    var size: CGSize {
        guard let setup = recorder?.setup.video else { return .zero }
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
        filmsEffects = !isWindow || overlay.feedback != nil

        watermark = WatermarkOverlay(frame: frame)
        watermark?.show()

        // Let the window server register the overlay windows before ScreenCaptureKit looks for them.
        if filmsEffects || webcam != nil || watermark != nil { try? await Task.sleep(for: .milliseconds(200)) }
        recorder = try await makeRecorder(captureSetup())
        effects?.start()
        let events = RecordingEventRecorder(area: frame, recordsWindows: !isWindow, cursorless: settings.rendersCursorLater,
                                            forAgent: agent != nil, forEditor: recorder?.setup.separate != nil,
                                            time: Self.clock(of: recorder))
        if let pointed {
            events.onPoint = { [target] in pointed.add($0, of: target, showing: overlay.panel) }
        }
        events.start()
        self.events = events
        effects?.record(to: events)
        eventSaver = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveEvents() }
        }

        let insideFrame = if case .display = target { true } else { false }
        let outline = RecordingOutline(frame: frame, insideFrame: insideFrame)
        outline.show()
        self.outline = outline

        // The clock exists since the pre-record bar closed; the recording starts now.
        clock.reset()
        let controller = RecordingController.shared
        let controls = RecordingControls(clock: clock, drawing: drawing, pointed: pointed,
                                         togglePause: { controller.togglePause() },
                                         stop: { Task { await CaptureCoordinator.shared.stopRecording() } },
                                         toggleDraw: { controller.togglePencil() },
                                         togglePointing: { controller.togglePointing() },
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

    /// What is filmed: the video as it should look and, for the video editor, the screen with the drawings alone. A GIF has
    /// no editor, and a recording for an agent is one flat video.
    private func captureSetup() async throws -> StreamRecorder.Setup {
        let drawings = filmsEffects ? effects?.panel : nil
        let overlays: [NSWindow] = [drawings, effects?.feedback, webcam?.panel, watermark?.panel].compactMap { $0 }
        let video = try await CaptureSetup.make(for: target, settings: settings, overlays: overlays)
        guard settings.format == .video, agent == nil, let editorFPS = video.editorFPS else { return StreamRecorder.Setup(video: video) }
        let screen = try? await CaptureSetup.make(for: target, settings: settings, overlays: [drawings, watermark?.panel].compactMap { $0 },
                                                  editorFPS: editorFPS)
        return StreamRecorder.Setup(video: video, separate: screen)
    }

    /// Writes what happened so far into the recording's folder, off the main thread.
    private func saveEvents() {
        guard let recorder, let events else { return }
        let folder = recorder.folder, recorded = events.recorded
        let shapes = recorder.setup.separate == nil ? nil : events.cursorShapes
        saving = Task.detached(priority: .utility) {
            try? recorded.json().write(to: folder.events, options: .atomic)
            if let shapes { folder.write(PointerCaptureFile(recorded, shapes: shapes)) }
        }
    }

    /// What happened during the recording, for Report for AI, with the cursor track for the video editor.
    var recordedEvents: RecordingEvents? { events?.recorded }

    /// The video time of `recorder`, nil while it is paused or gone. A restart makes a new recorder, so a new clock.
    private static func clock(of recorder: StreamRecorder?) -> @Sendable () -> Double? {
        { [weak recorder] in recorder?.videoTime() }
    }

    /// The pencil on the bar: draws, or stops drawing. Beside the element tool's own button it goes over to the pen.
    func togglePencil() {
        if pointed != nil, drawing.tool == .element {
            drawing.tool = .pen
            setDrawing(true)
        } else {
            setDrawing(!drawing.isOn)
        }
    }

    /// The element tool on the bar.
    func togglePointing() {
        if drawing.isOn, drawing.tool == .element { return setDrawing(false) }
        drawing.tool = .element
        setDrawing(true)
    }

    /// Draw mode: the overlay takes the mouse, the palette shows, and Esc leaves it. Not while paused:
    /// what is drawn then would be in the video without a moment in the report.
    func setDrawing(_ on: Bool) {
        guard drawing.isOn != on, !on || !clock.isPaused else { return }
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
        guard let effects, drawing.penIsDown != on, !on || !clock.isPaused else { return }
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
            try await recorder.film(captureSetup())
        } catch {
            filmsEffects = false
            Toast.show("Drawings cannot be filmed in this recording", symbol: "exclamationmark.triangle.fill")
        }
    }

    /// A recorder for `setup`, already capturing.
    private func makeRecorder(_ setup: StreamRecorder.Setup) async throws -> StreamRecorder {
        let folder = try RecordingFolder.create(for: Storage.newURL(extension: "mp4"))
        let recorder = try StreamRecorder(folder: folder, setup: setup, quality: settings.quality)
        if setup.separate != nil {
            var manifest = CaptureManifest()
            (manifest.pixelWidth, manifest.pixelHeight) = (setup.video.width, setup.video.height)
            manifest.pixelScale = Double(setup.video.width) / target.cocoaFrame.width
            manifest.includesSystemAudio = setup.video.configuration.capturesAudio
            manifest.includesMicrophone = setup.video.configuration.captureMicrophone
            manifest.pointerSynthesized = settings.showCursor
            manifest.pressEffectsBaked = false
            manifest.pressEffectsEnabled = settings.highlightClicks
            folder.write(manifest)
            webcam?.film(into: recorder)
        }
        recorder.onFailure = { error in
            Task { @MainActor in await RecordingController.shared.recorderFailed(error) }
        }
        do { try await recorder.start() } catch {
            _ = await recorder.finish(discard: true)
            throw error
        }
        return recorder
    }

    func setPaused(_ paused: Bool) {
        guard let recorder, clock.isPaused != paused else { return }
        if paused {
            setPen(false, keep: true)
            setDrawing(false)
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
        await saving?.value
        _ = await previous.finish(discard: true)
        recorder = try await makeRecorder(previous.setup)
        clock.reset()
        outline?.setPaused(false)
        events?.restart(time: Self.clock(of: recorder))
        effects?.restart()
        pointed?.clear()
    }

    /// Releases everything, newest first. The controls go at once; the filmed overlays stay until the recorder
    /// has stopped, so the last frames still show them. Returns the folder when `keep` is set and something was recorded.
    @discardableResult
    func tearDown(keep: Bool) async -> RecordingFolder? {
        setPen(false, keep: true)
        setDrawing(false)
        HotKeyCenter.shared.unregisterTemporary(drawKey)
        drawKey = nil
        eventSaver?.invalidate()
        eventSaver = nil
        events?.stop()
        bar?.close()
        bar = nil
        outline?.close()
        outline = nil
        let recorder = self.recorder
        self.recorder = nil
        await saving?.value
        let finished = await recorder?.finish(discard: !keep) == true
        if finished, let recorder, recorder.setup.separate != nil, let input = events?.editorInput {
            recorder.folder.write(input)
        }
        effects?.stop()
        effects = nil
        watermark?.close()
        watermark = nil
        webcam?.close()
        webcam = nil
        if hidIcons { DesktopIcons.setHidden(false) }
        hidIcons = false
        return finished ? recorder?.folder : nil
    }
}
