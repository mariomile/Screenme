import AppKit
import ApplicationServices

/// Everything recorded during one recording: the size of the recorded area and the events in time order.
/// Kept in memory by recording file, and next to it as a hidden JSON file so a report made later still finds it.
/// Older files also hold `pointer`, a coarser pointer path the cursor track replaced; it is not read.
struct RecordingEvents: Codable, Equatable {
    var width: Double
    var height: Double
    var events: [RecordingEvent]
    /// Display and area recordings: the windows over the area, stored when they changed, about once a second.
    var windows: [WindowSnapshot]?
    /// The pointer's path and button presses, for the video editor's zoom and cursor, and for auto-crop.
    /// Nil in older recordings.
    var cursor: CursorTrack? = nil

    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// The pins and drawings, as marks on the video editor's timeline.
    var marks: [CaptureManifest.Mark] {
        events.compactMap { event in
            switch event.action {
            case .pin(let number, _, _): CaptureManifest.Mark(time: event.time, note: "Pin \(number)")
            case .drawing: CaptureManifest.Mark(time: event.time, note: "Drawing")
            default: nil
            }
        }
    }

    /// With what Hide sensitive info when sharing finds in element names, window titles and pages masked.
    func hidingSensitive() -> RecordingEvents {
        func mask(_ text: String) -> String { SensitiveInfo.mask(text).text }
        var masked = self
        for index in masked.events.indices {
            switch masked.events[index].action {
            case .click(let point, let button, let element):
                masked.events[index].action = .click(point, button, element: element.map(mask))
            case .drag(let from, let to, let until, let element):
                masked.events[index].action = .drag(from: from, to: to, until: until, element: element.map(mask))
            case .pin(let number, let point, let element?):
                masked.events[index].action = .pin(number, at: point, element: RecordingEvent.Element(name: element.name.map(mask), box: element.box))
            case .page(let title, let url):
                masked.events[index].action = .page(title: mask(title), url: SensitiveInfo.mask(address: url))
            case .app(let name, let window):
                masked.events[index].action = .app(name, window: window.map(mask))
            case .pin, .scroll, .shortcut, .drawing:
                break
            }
        }
        for index in masked.windows?.indices ?? 0..<0 {
            for window in masked.windows![index].windows.indices {
                masked.windows![index].windows[window].title = masked.windows![index].windows[window].title.map(mask)
            }
        }
        return masked
    }

    // MARK: Store

    @MainActor private static var recorded: [URL: RecordingEvents] = [:]
    /// A recording that goes to the Trash is forgotten; its sidecar goes with it (`Sidecar.trash(with:)`).
    @MainActor private static let forgetsTrashed = Sidecar.onTrash { recorded[$0] = nil }

    /// Kept in memory and in the hidden sidecar `Sidecar.events` next to the recording.
    @MainActor
    static func record(_ events: RecordingEvents, for video: URL) {
        _ = forgetsTrashed
        recorded[video] = events
        try? events.json().write(to: Sidecar.events.url(for: video), options: .atomic)
    }

    /// The events of a recording, from memory or from its sidecar. Nil for recordings made without them.
    @MainActor
    static func events(for video: URL) -> RecordingEvents? {
        if let events = recorded[video] { return events }
        guard let data = try? Data(contentsOf: Sidecar.events.url(for: video)) else { return nil }
        return try? JSONDecoder().decode(RecordingEvents.self, from: data)
    }

    // MARK: Shortcuts

    /// The label for a key press worth recording, or nil. Only shortcuts (a key with ⌘, ⌃ or ⌥) and Return, Enter,
    /// Esc, Tab and the arrows: never plain typing, which may be a password.
    static func shortcut(keyCode: UInt16, flags: NSEvent.ModifierFlags, characters: String?) -> String? {
        let commandLike = !flags.intersection([.command, .option, .control]).isEmpty
        let navigation: Set<UInt16> = [36, 76, 53, 48, 123, 124, 125, 126]
        guard commandLike || navigation.contains(keyCode) else { return nil }
        return RecordingEffects.label(keyCode: keyCode, flags: flags, characters: characters)
    }
}

/// Records the events of a running recording: clicks (with the element under the pointer when Accessibility is
/// allowed), drags, scrolls, shortcuts, app and window switches, drawings and pins, with the pointer's path through
/// its `CursorRecorder`. `time` gives the video time of now, nil while paused.
@MainActor
final class RecordingEventRecorder {
    private let area: CGRect
    private let recordsWindows: Bool
    private let cursorless: Bool
    private let forAgent: Bool
    private let forEditor: Bool
    /// Called with each pin and drawing as it is recorded.
    var onPoint: ((RecordingEvent) -> Void)?
    private var time: @Sendable () -> Double?
    private var cursor: CursorRecorder
    private var shapes: CursorShapes?
    private(set) var events: [RecordingEvent] = []
    private var windows: [WindowSnapshot] = []
    private var monitors: [Any] = []
    private var poll: Timer?
    private var lastApp: (app: String, window: String?)?
    /// Bumped by `restart`, so an element name looked up for a thrown-away take is not added to the new one.
    private var take = 0

    /// `area` is the recorded area in global Cocoa coordinates. `recordsWindows` (display and area recordings) also
    /// records the windows over it, so the report can crop each keyframe to where things happened. `cursorless`: the
    /// recording is filmed without the cursor (Smooth cursor). `forAgent`: also records the pages the browser shows, and
    /// asks browsers and web apps to name what is clicked inside a page. `forEditor`: also records the pointer's shapes.
    init(area: CGRect, recordsWindows: Bool, cursorless: Bool, forAgent: Bool = false, forEditor: Bool = false,
         time: @escaping @Sendable () -> Double?) {
        self.area = area
        self.recordsWindows = recordsWindows
        self.cursorless = cursorless
        self.forAgent = forAgent
        self.forEditor = forEditor
        self.time = time
        cursor = CursorRecorder(area: area, hidden: cursorless, time: time)
        shapes = forEditor ? CursorShapes(time: time) : nil
    }

    /// What was recorded so far, for the video editor.
    var editorInput: PointerCaptureFile { PointerCaptureFile(recorded, shapes: cursorShapes) }

    /// The shapes the pointer took so far.
    var cursorShapes: CursorShapes.Record { shapes?.record ?? CursorShapes.Record() }

    /// Everything recorded so far, events in time order, with the pointer's path.
    var recorded: RecordingEvents {
        RecordingEvents(width: area.width, height: area.height, events: events.sorted { $0.time < $1.time },
                        windows: recordsWindows ? windows : nil, cursor: cursor.track)
    }

    func start() {
        AppAccessibility.start()
        cursor.start()
        shapes?.start()
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .leftMouseUp], handler: { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.mouse(type) }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            let delta = CGVector(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY)
            MainActor.assumeIsolated { self?.scroll(delta) }
        }) { monitors.append(monitor) }
        // Key events reach other apps' monitors only with Accessibility.
        if Permission.accessibility.isGranted, let monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            let keys = RecordingEvents.shortcut(keyCode: event.keyCode, flags: event.modifierFlags, characters: event.charactersIgnoringModifiers)
            MainActor.assumeIsolated { if let keys { self?.add { .shortcut(keys, time: $0) } } }
        }) { monitors.append(monitor) }
        look()
        poll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
    }

    func stop() {
        cursor.stop()
        shapes?.stop()
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        poll?.invalidate()
        poll = nil
        AppAccessibility.stop()
    }

    /// A restart: what was recorded so far belongs to the take that was thrown away. The new take runs on `time`.
    func restart(time: @escaping @Sendable () -> Double?) {
        self.time = time
        cursor.stop()
        cursor = CursorRecorder(area: area, hidden: cursorless, time: time)
        cursor.start()
        shapes?.stop()
        shapes = forEditor ? CursorShapes(time: time) : nil
        shapes?.start()
        events.removeAll()
        windows.removeAll()
        pressed = nil
        lastApp = nil
        lastPage = nil
        take += 1
        look()
    }

    func addDrawing(_ tool: LiveDrawTool, color: LiveDrawColor, box: CGRect, tip: CGPoint?) {
        add { .drawing(tool, color: color, box: box, tip: tip, time: $0) }.map { onPoint?($0) }
    }

    /// Records a pin now. `element` finds what it was dropped on, which takes its app a moment.
    func addPin(_ number: Int, at point: CGPoint, element: @escaping @MainActor () async -> RecordingEvent.Element?) {
        guard var pin = add({ .pin(number, at: point, time: $0) }) else { return }
        let take = self.take
        Task {
            let element = await element()
            guard self.take == take, let index = events.firstIndex(of: pin) else { return }
            pin.action = .pin(number, at: pin.point ?? point, element: element)
            events[index] = pin
            onPoint?(pin)
        }
    }

    /// The event added, nil while paused.
    @discardableResult
    private func add(_ make: (Double) -> RecordingEvent) -> RecordingEvent? {
        guard let now = time() else { return nil }
        let event = make(now)
        events.append(event)
        return event
    }

    // MARK: Clicks

    /// The left click in progress: its event and where it went down, to turn it into a drag when it moves.
    private var pressed: (index: Int, point: CGPoint)?

    /// A point in global Cocoa coordinates, in points from the top-left corner of the area.
    private func local(_ location: CGPoint) -> CGPoint {
        CGPoint(x: location.x - area.minX, y: area.maxY - location.y)
    }

    private func mouse(_ type: NSEvent.EventType) {
        switch type {
        case .leftMouseDown:
            cursor.press(down: true)
            click(.left)
        case .rightMouseDown:
            click(.right)
        case .leftMouseUp:
            cursor.press(down: false)
            mouseUp()
        default:
            break
        }
    }

    private func click(_ button: MouseButton) {
        let location = NSEvent.mouseLocation
        guard area.contains(location), let now = time() else { return }
        let point = local(location)
        events.append(.click(at: point, button: button, time: now))
        pressed = button == .left ? (events.count - 1, point) : nil
        guard Permission.accessibility.isGranted else { return }
        let index = events.count - 1, take = self.take
        // Accessibility asks the clicked app, which is busy with the click: never on the main thread.
        let global = CGPoint(x: location.x, y: CaptureTarget.primaryHeight - location.y)
        Task.detached {
            guard let name = ScreenElement.at(global)?.name else { return }
            await MainActor.run {
                guard self.take == take, index < self.events.count,
                      case .click(let point, let button, nil) = self.events[index].action else { return }
                self.events[index].action = .click(point, button, element: name)
            }
        }
    }

    /// A press that moved more than 12 points before it was let go was a drag: its click becomes one.
    private func mouseUp() {
        guard let pressed, pressed.index < events.count else { return }
        self.pressed = nil
        let end = local(NSEvent.mouseLocation)
        guard hypot(end.x - pressed.point.x, end.y - pressed.point.y) > 12, let now = time(),
              case .click(let start, _, let element) = events[pressed.index].action else { return }
        events[pressed.index].action = .drag(from: start, to: CGPoint(x: end.x.rounded(), y: end.y.rounded()), until: now, element: element)
    }

    // MARK: Scrolls

    /// Scrolling over the area. Wheel events less than 0.6 s apart are one scroll, which ends at the last of them.
    private func scroll(_ delta: CGVector) {
        let location = NSEvent.mouseLocation
        guard delta != .zero, area.contains(location), let now = time() else { return }
        if let index = events.indices.last, case .scroll(let point, let direction, let until) = events[index].action, now - until < 0.6 {
            events[index].action = .scroll(at: point, direction, until: now)
            return
        }
        let direction: ScrollDirection = abs(delta.dy) >= abs(delta.dx) ? (delta.dy < 0 ? .down : .up) : (delta.dx < 0 ? .right : .left)
        events.append(.scroll(at: local(location), direction, time: now))
    }

    // MARK: Apps and windows

    /// At the start and once a second: the front app and the windows over the area, from one copy of the window list.
    private func look() {
        let windows = OnScreenWindow.others()
        checkFrontApp(windows)
        checkWindows(windows)
        if forAgent { checkPage(windows) }
    }

    /// Adds an event when the frontmost app or its front window changed. Screenme itself is not an app switch.
    private func checkFrontApp(_ windows: [OnScreenWindow]) {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let name = app.localizedName else { return }
        let title = windows.first { $0.pid == app.processIdentifier }?.title
        let window = title?.isEmpty == false ? title : nil
        if let lastApp, lastApp.app == name, lastApp.window == window { return }
        guard let now = time() else { return }
        lastApp = (name, window)
        if forAgent { AppAccessibility.open(app.processIdentifier) }
        events.append(.app(name, window: window, time: now))
    }

    private var lastPage: String?
    private var isReadingPage = false

    /// Adds an event when the browser in front, over the area, shows another page. Asked every time and not only when
    /// the window's title changes: web apps often keep one title for all their pages.
    private func checkPage(_ windows: [OnScreenWindow]) {
        guard !isReadingPage, let now = time(), let app = NSWorkspace.shared.frontmostApplication, let bundleID = app.bundleIdentifier,
              BrowserPage.isBrowser(bundleID),
              windows.first(where: { $0.pid == app.processIdentifier })?.bounds.intersects(area.cocoaFlipped) == true else { return }
        isReadingPage = true
        let take = self.take
        Task {
            // Never a permission question in the middle of a recording: `PreRecordUI` asks before it.
            let page = await BrowserPage.isAllowed(in: bundleID) ? await BrowserPage.current(in: bundleID) : nil
            isReadingPage = false
            guard let page, self.take == take, page.url != lastPage else { return }
            lastPage = page.url
            events.append(.page(page.title, url: page.url, time: now))
        }
    }

    /// Stores the windows over the area when they changed since the last look.
    private func checkWindows(_ list: [OnScreenWindow]) {
        guard recordsWindows, let now = time() else { return }
        let found = Self.windows(list, over: area)
        if found == windows.last?.windows { return }
        windows.append(WindowSnapshot(time: now, windows: found))
    }

    /// The windows in `list` that overlap `area` (global Cocoa coordinates), front to back, in points from its
    /// top-left corner.
    private static func windows(_ list: [OnScreenWindow], over area: CGRect) -> [WindowSnapshot.Window] {
        let top = area.cocoaFlipped
        return list.compactMap { window in
            let bounds = window.bounds
            guard bounds.width >= 50, bounds.height >= 50, bounds.intersects(top) else { return nil }
            return WindowSnapshot.Window(app: window.app ?? "an app", title: window.title?.isEmpty == false ? window.title : nil,
                                         x: (bounds.minX - top.minX).rounded(), y: (bounds.minY - top.minY).rounded(),
                                         width: bounds.width.rounded(), height: bounds.height.rounded())
        }
    }
}
