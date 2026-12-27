import AppKit
import ScreenCaptureKit

/// Routes every user action (shortcut, menu, `screenme://` link, All-in-One, Quick Access) to the module that does it.
/// Modules never call each other's selection or capture code directly: they go through here.
@MainActor
final class CaptureCoordinator {
    static let shared = CaptureCoordinator()

    /// True from the moment a capture starts until its file is delivered, including the GIF conversion
    /// after a recording stops. Only one capture runs at a time.
    private var busy = false
    /// Last area captured, for "Capture Previous Area".
    private var previousArea: CaptureTarget?
    private(set) var lastCapture: CaptureItem?

    private init() {
        // A capture that no longer exists (moved to the Trash) is no longer the one to pin.
        Sidecar.onTrash { [weak self] url in
            if self?.lastCapture?.url == url { self?.lastCapture = nil }
        }
    }

    /// `target` comes from a `screenme://` link and replaces the selection overlay. `repeating`: an Area capture picked
    /// from the All-in-One bar with its Repeat toggle on.
    func perform(_ action: ShortcutAction, target: ActionLink.Target? = nil, repeating: Bool = false) {
        if action == .recordScreen && RecordingController.shared.isRecording
            || action == .annotateForAI && RecordingController.shared.agentDelivery != nil {
            Task { await stopRecording() }
            return
        }
        guard !RecordingController.shared.isRecording else { return }
        if action.requiresScreenRecording, !Permission.screenRecording.isGranted {
            OnboardingWindow.show()
            return
        }

        // Instant actions open or toggle something and return: they never wait for a capture.
        switch action {
        case .allInOne:
            // Not over a capture in progress; the shortcut still closes an open bar.
            guard !busy || AllInOneHUD.isOpen else { return }
            AllInOneHUD.show { [weak self] choice, target, repeating in self?.perform(choice, target: target, repeating: repeating) }
            return
        case .pinLastCapture:
            if let lastCapture { PinWindow.pin(lastCapture) }
            return
        case .openHistory:
            LibraryWindow.show()
            return
        case .toggleDesktopIcons:
            DesktopIcons.toggle()
            return
        default:
            break
        }

        // A capture shortcut or link while the All-in-One bar is open picks that capture from the bar, with the link's target.
        if AllInOneHUD.isOpen {
            AllInOneHUD.choose(action, target: target)
            return
        }
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                // A link's target replaces the picker, so there is nothing to repeat.
                if let shot = try await capture(action, target: target, repeating: repeating && target == nil) {
                    try await deliver(shot)
                }
            } catch {
                report(error)
            }
        }
    }

    /// A picture just taken, and what happens to it next.
    private struct Shot {
        let image: CGImage
        /// The image's pixels per point.
        let scale: CGFloat
        /// Where the picture came from, for its notch cover, its context (Copy for AI) and drawing in place.
        /// Nil for a scrolling capture, which is taller than what was on screen.
        var target: CaptureTarget?
        var plan: AfterCapture
    }

    /// Does `action`. A screenshot comes back for `perform` to deliver, so nothing hidden for it stays hidden meanwhile;
    /// nil when the user cancelled and for the actions that finish here.
    /// `repeating`: an Area capture whose picker stays open for several shots, each delivered as it is taken.
    private func capture(_ action: ShortcutAction, target: ActionLink.Target?, repeating: Bool = false) async throws -> Shot? {
        var hidIcons = false
        if action.writesScreenshot, Prefs[Pref.hideDesktopIconsInShots] {
            hidIcons = await DesktopIcons.hideForCapture(settle: true)
        }
        defer { if hidIcons { DesktopIcons.setHidden(false) } }

        switch action {
        case .allInOne, .pinLastCapture, .openHistory, .toggleDesktopIcons:
            break // handled in `perform`

        case .captureArea:
            if repeating {
                // Each shot goes through the normal after-capture flow; a failed one is a toast and the picker stays.
                await SelectionOverlay.selectRepeatedly { [weak self] result in
                    guard let self else { return }
                    do { try await deliver(shot(result)) } catch { report(error) }
                }
                return nil
            }
            guard let result = try await select(.screenshot, target) else { return nil }
            return try await shot(result, drawable: target == nil)

        case .captureWindow:
            guard let result = try await select(.window, target) else { return nil }
            return try await shot(result)

        case .captureFullscreen:
            return try await shot(SelectionResult(target: .display(.underMouse), frozenImage: nil))

        case .capturePreviousArea:
            guard let previousArea else { throw ScreenmeError.nothingToCapture }
            return try await shot(SelectionResult(target: previousArea, frozenImage: nil), drawable: true)

        case .selfTimer:
            guard let result = try await select(.screenshot, target) else { return nil }
            // Clicks go through the ring: the user may be opening the menu or hover state to capture.
            guard await Countdown.run(seconds: Prefs[Pref.selfTimerSeconds], around: result.target.cocoaFrame,
                                      cancelsOnClick: false) else { return nil }
            return try await shot(SelectionResult(target: result.target, frozenImage: nil))

        case .captureText:
            guard let recognized = try await recognizedText(target) else { return nil }
            Clipboard.copyText(recognized.text)
            Toast.show("Text copied", symbol: "doc.on.clipboard")

        case .translateText:
            guard let recognized = try await recognizedText(target) else { return nil }
            try await TranslationPanel.translateAndShow(recognized.text, near: recognized.area)

        case .pickColor:
            await ScreenColorPicker.run()

        case .measure:
            try await MeasureOverlay.run()

        case .scrollingCapture:
            guard let result = try await select(.scrolling, target) else { return nil }
            guard let image = try await ScrollingCapture.run(result.target) else { return nil }
            return Shot(image: image, scale: result.target.pixelScale, plan: .plan(for: .image))

        case .recordScreen:
            guard let result = try await select(.recording, target) else { return nil }
            try await RecordingController.shared.start(result.target, usingSavedSettings: target != nil)

        case .annotateForAI:
            let resolved = try await target?.captureTarget() ?? .display(.underMouse)
            // Asked the first time; without it the report says there is no narration.
            _ = await Permission.microphone.ensure()
            try await RecordingController.shared.start(resolved, annotating: true)
            guard RecordingController.shared.agentDelivery != nil else { return nil }
            // Held since the press that started it: that is already a drawing.
            if annotateGesture.isHeld { RecordingController.shared.setPen(true) }
            if let keys = ShortcutStore.combo(for: .annotateForAI)?.display {
                Toast.show("Hold \(keys) to draw, tap it to stop", symbol: "scribble.variable", duration: 3)
            }
        }
        return nil
    }

    /// What the user picks in the overlay, or what a link names.
    private func select(_ mode: SelectionMode, _ target: ActionLink.Target?) async throws -> SelectionResult? {
        guard let target else { return await SelectionOverlay.select(mode) }
        return SelectionResult(target: try await target.captureTarget(), frozenImage: nil)
    }

    /// The text in what the user picks or the link names, and where it was (global Cocoa coordinates).
    /// Nil when the user cancels or there is no text, which a toast says.
    private func recognizedText(_ target: ActionLink.Target?) async throws -> (text: String, area: CGRect)? {
        guard let result = try await select(.text, target) else { return nil }
        let text = try await TextRecognizer.recognize(try await image(for: result))
        guard !text.isEmpty else {
            Toast.show("No text found", symbol: "text.viewfinder")
            return nil
        }
        return (text, result.target.cocoaFrame)
    }

    // MARK: Screenshots

    /// Takes the picture of what was picked. `drawable`: the user is there to draw on it; `deliver` does so for an area.
    private func shot(_ result: SelectionResult, drawable: Bool = false) async throws -> Shot {
        if case .area = result.target { previousArea = result.target }
        return Shot(image: try await image(for: result), scale: result.target.pixelScale, target: result.target,
                    plan: .plan(for: .image, drawable: drawable))
    }

    /// The frozen picture when the picker had one, otherwise a fresh capture.
    private func image(for result: SelectionResult) async throws -> CGImage {
        if let frozen = result.frozenImage { return frozen }
        return try await Capturer.screenshot(result.target)
    }

    /// Writes the capture, adds it to the Library and follows its plan. The notch cover, the watermark and the encoding
    /// run off the main thread; meanwhile a Quick Access card already shows the picture from memory and waits for the file.
    @discardableResult
    private func deliver(_ shot: Shot) async throws -> CaptureItem {
        let context = shot.target.map(CaptureContexts.context(of:))
        let item = CaptureItem(url: Storage.newURL(extension: Prefs[Pref.imageFormat].fileExtension), kind: .image, source: context?.source)
        if let context { CaptureContexts.record(context, for: item.url) }
        let cover = shot.target.flatMap(Notch.cover(for:))
        Sounds.shutter()
        let picture = Task.detached(priority: .userInitiated) { [image = shot.image] in
            Watermark.applied(to: cover?.applied(to: image) ?? image)
        }
        let written = Task.detached(priority: .userInitiated) { [scale = shot.scale] in
            try Storage.write(await picture.value, to: item.url, scale: scale)
        }
        let file = Task {
            try await written.value
            record(item)
            return item.url
        }

        var plan = shot.plan
        if plan.drawFirst, case .area(let area, let screen) = shot.target {
            switch await AreaMarkup.run(item, picture: await picture.value, scale: shot.scale, area: area, screen: screen, file: file) {
            case .done(let copied): plan.copy = !copied
            case .closed: plan = AfterCapture()
            case .edit(let controller):
                AnnotationEditor.open(controller)
                plan = AfterCapture()
            }
            // The card shows what was drawn, from the file.
            try await afterCapture(item, plan, file: file)
        } else {
            try await afterCapture(item, plan, preview: shot.image, file: file)
        }
        return item
    }

    // MARK: Annotate for AI

    private var annotateGesture = AnnotateGesture()

    func annotateKeyPressed() {
        annotate(annotateGesture.press(at: ProcessInfo.processInfo.systemUptime, recording: RecordingController.shared.agentDelivery != nil))
    }

    func annotateKeyReleased() {
        annotateGesture.release(at: ProcessInfo.processInfo.systemUptime).forEach(annotate)
    }

    private func annotate(_ step: AnnotateGesture.Step) {
        switch step {
        case .start, .stop: perform(.annotateForAI)
        case .penDown: RecordingController.shared.setPen(true)
        case .penUp(let keep): RecordingController.shared.setPen(false, keep: keep)
        }
    }

    // MARK: Recordings

    /// Stops the recording and delivers it. Busy until then, so a new capture cannot start
    /// while a recording is still turning into a GIF. `reportForAI`: also make a Report for AI, after the busy window.
    /// `quietly`: only added to the Library, without the after-recording actions, as for an agent's recording.
    /// A recording for an agent always becomes its report: copied, or opened as tasks to review (`AgentDelivery`).
    @discardableResult
    func stopRecording(reportForAI: Bool = Prefs[Pref.afterRecordingAIReport], quietly: Bool = false) async -> CaptureItem? {
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        let delivery = quietly ? nil : RecordingController.shared.agentDelivery
        guard let item = await RecordingController.shared.stop() else { return nil }
        // The file is complete: nothing is left to wait for or to fail.
        record(item)
        switch delivery {
        case .copy:
            Task { if await AIReporter.make(item, reveal: false) { CaptureAction.reportForAI.confirm() } }
            return item
        case .review:
            Task {
                do { AgentPromptWindow.show(try await AIReporter.create(item)) } catch { report(error) }
            }
            return item
        case nil:
            break
        }
        if !quietly { try? await afterCapture(item, .plan(for: item.kind), file: Task { item.url }) }
        // Outside the busy window: transcribing can take a while, and a new capture need not wait for it.
        if reportForAI, CaptureAction.reportForAI.isAvailable(for: item.kind) {
            Task { await CaptureAction.reportForAI.perform(item) }
        }
        return item
    }

    /// Finishes the recordings that were running when Screenme went, and shows them like new ones.
    func recoverRecordings() async {
        for item in await RecordingFolder.recover(in: Storage.directory) {
            record(item)
            QuickAccess.shared.show(item, preview: nil, file: Task { item.url })
            Toast.show("Recovered a recording", symbol: "arrow.counterclockwise", duration: 3)
        }
    }

    // MARK: Agents

    /// A screenshot an agent asked for over the agent socket. Unlike `perform`, it waits for the file and returns it,
    /// skips the after-capture actions (the agent asks for those with `act`), and a failure goes back to the agent
    /// instead of a toast. `target` nil is the screen under the pointer.
    /// `scrolling`: a scrolling capture that scrolls by itself to the end of the content.
    func agentScreenshot(_ target: ActionLink.Target?, scrolling: Bool = false) async throws -> CaptureItem {
        try checkReadyForAgent()
        busy = true
        defer { busy = false }
        var hidIcons = false
        if Prefs[Pref.hideDesktopIconsInShots] {
            hidIcons = await DesktopIcons.hideForCapture(settle: true)
        }
        defer { if hidIcons { DesktopIcons.setHidden(false) } }
        let resolved = try await target?.captureTarget() ?? .display(.underMouse)
        if scrolling {
            guard let image = try await ScrollingCapture.run(resolved, forAgent: true) else {
                throw AgentError("The scrolling capture was cancelled")
            }
            return try await deliver(Shot(image: image, scale: resolved.pixelScale, plan: AfterCapture()))
        }
        if case .area = resolved { previousArea = resolved }
        return try await deliver(Shot(image: try await Capturer.screenshot(resolved), scale: resolved.pixelScale, target: resolved,
                                      plan: AfterCapture()))
    }

    /// Starts a recording with the saved recording settings, without the pre-record bar.
    func agentStartRecording(_ target: ActionLink.Target?) async throws {
        try checkReadyForAgent()
        busy = true
        defer { busy = false }
        let resolved = try await target?.captureTarget() ?? .display(.underMouse)
        try await RecordingController.shared.start(resolved, usingSavedSettings: true)
        guard RecordingController.shared.isRecording else { throw AgentError("The recording did not start") }
    }

    /// Stops the recording an agent (or the user) started and returns the finished file.
    func agentStopRecording() async throws -> CaptureItem {
        guard RecordingController.shared.isRecording else { throw AgentError("No recording is running") }
        guard let item = await stopRecording(reportForAI: false, quietly: true) else { throw AgentError("The recording could not be saved") }
        return item
    }

    private func checkReadyForAgent() throws {
        guard Permission.screenRecording.isGranted else {
            throw AgentError("Screenme does not have the Screen Recording permission. Turn it on in System Settings > "
                + "Privacy & Security > Screen & System Audio Recording.")
        }
        guard !RecordingController.shared.isRecording else { throw AgentError("A recording is running. Stop it first.") }
        guard !busy else { throw AgentError("Another capture is in progress. Try again when it ends.") }
    }

    // MARK: After capture

    /// Makes `item` the last capture (for Pin Last Capture) and adds it to the Library, without the after-capture
    /// actions. For a new file that opens somewhere itself, like a combined image.
    func record(_ item: CaptureItem) {
        lastCapture = item
        CaptureHistory.shared.add(item)
    }

    /// Runs `plan` on a new capture. A Quick Access card shows at once, from `preview` while
    /// `file` is still being written; everything else waits for the file, and nothing happens when writing it fails.
    private func afterCapture(_ item: CaptureItem, _ plan: AfterCapture, preview: CGImage? = nil, file: Task<URL, Error>) async throws {
        if plan.presentation == .quickAccess { QuickAccess.shared.show(item, preview: preview, file: file) }
        _ = try await file.value
        if plan.copy { Clipboard.copy(item) }
        if plan.save { _ = try? Storage.save(item) }
        if plan.pin { PinWindow.pin(item) }
        if plan.presentation == .editor { item.kind == .image ? AnnotationEditor.open(item) : VideoEditor.open(item) }
    }

    // MARK: Helpers

    /// A toast, so a failed capture never blocks the next shortcut, link or CLI call. Only a missing
    /// Screen Recording permission, which the user must fix, is an alert.
    func report(_ error: Error) {
        if !Permission.screenRecording.isGranted {
            Feedback.alert(error.localizedDescription,
                           detail: "Screenme needs Screen Recording permission. Open Settings > Permissions to turn it on.")
        } else {
            Feedback.failure(error.localizedDescription, duration: 3.2)
        }
    }
}

/// What happens to a new capture, from the after-capture settings: the file actions, then where it opens.
/// Empty, it is only written and added to the Library, as for an agent's capture.
struct AfterCapture: Equatable {
    enum Presentation { case editor, quickAccess, none }

    /// An area is drawn on in place first; the rest runs when the user is done, and always copies.
    var drawFirst = false
    var copy = false
    var save = false
    var pin = false
    var presentation = Presentation.none

    /// The editor opens instead of Quick Access. GIFs have no editor, so a GIF recording falls back to Quick Access.
    /// `drawable`: an area the user just picked. The editor has the same tools, so drawing in place gives way to it.
    static func plan(for kind: CaptureItem.Kind, drawable: Bool = false) -> AfterCapture {
        switch kind {
        case .image:
            AfterCapture(drawFirst: drawable && Prefs[Pref.afterAreaDraw] && !Prefs[Pref.afterShotOpenEditor],
                         copy: Prefs[Pref.afterShotCopy], save: Prefs[Pref.afterShotSave], pin: Prefs[Pref.afterShotPin],
                         presentation: Prefs[Pref.afterShotOpenEditor] ? .editor : Prefs[Pref.afterShotQuickAccess] ? .quickAccess : .none)
        case .video, .gif:
            AfterCapture(copy: Prefs[Pref.afterRecordingCopy], save: Prefs[Pref.afterRecordingSave],
                         presentation: Prefs[Pref.afterRecordingOpenEditor] && kind == .video ? .editor
                             : Prefs[Pref.afterRecordingQuickAccess] ? .quickAccess : .none)
        }
    }
}
