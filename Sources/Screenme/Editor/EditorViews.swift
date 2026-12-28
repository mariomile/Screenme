import AppKit
import SwiftUI

// MARK: - Color bridging

extension RGBA {
    var color: Color { Color(nsColor: nsColor) }
}

// MARK: - Root

/// The picture on a plain ground, with the tools floating under it and its look in a card at the side.
struct EditorRootView: View {
    @ObservedObject var c: EditorController

    private var showsLook: Bool { c.state.background.enabled }
    private var margins: NSEdgeInsets {
        NSEdgeInsets(top: 0, left: 0, bottom: DrawingDock<EmptyView, EmptyView>.height + Space.xl, right: showsLook ? LookCard.width + Space.xl : 0)
    }

    var body: some View {
        CanvasHost(controller: c, margins: margins)
            .overlay(alignment: .bottom) {
                DrawingDock(c: c) { EmptyView() } extra: { ZoomControls(c: c) }
                    .padding(.horizontal, Space.xl)
                    .padding(.bottom, Space.xl)
                    .padding(.trailing, showsLook ? LookCard.width + Space.xl : 0)
            }
            .overlay(alignment: .topTrailing) {
                if showsLook {
                    LookCard(c: c)
                        .padding(Space.xl)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .motion(.panel, value: showsLook)
            .frame(minWidth: AnnotationEditor.minimumSize.width, minHeight: AnnotationEditor.minimumSize.height)
            .sheet(item: $c.sheet) { sheet in
                switch sheet {
                case .resizeImage: ResizeImageSheet(c: c)
                case .resizeCanvas: ResizeCanvasSheet(c: c)
                }
            }
    }
}

struct CanvasHost: NSViewRepresentable {
    let controller: EditorController
    let margins: NSEdgeInsets

    func makeNSView(context: Context) -> CanvasView { CanvasView(controller: controller) }
    func updateNSView(_ nsView: CanvasView, context: Context) { nsView.setMargins(margins) }
}

// MARK: - Drawing dock

/// The controls under the picture, in the editor window and over an area capture: the options of the tool in use,
/// and the row of tools with undo and, at its ends, what the place adds.
struct DrawingDock<Leading: View, Extra: View>: View {
    @ObservedObject var c: EditorController
    @ViewBuilder let leading: Leading
    @ViewBuilder let extra: Extra

    private static var optionsHeight: CGFloat { 46 }
    private static var toolsHeight: CGFloat { ToolTile<EmptyView>.size.height + Space.s * 2 }
    static var height: CGFloat { optionsHeight + Space.m + toolsHeight }

    var body: some View {
        VStack(spacing: Space.m) {
            OptionsBar(c: c)
                .frame(height: Self.optionsHeight)
                .glassHUD(radius: Radius.card)
            HStack(spacing: Space.s) {
                leading
                ToolPalette(c: c)
                DockDivider()
                UndoRedoButtons(c: c)
                DockDivider()
                extra
            }
            .padding(.horizontal, Space.s)
            .frame(height: Self.toolsHeight)
            .fixedSize(horizontal: true, vertical: false)
            .glassHUD(radius: Radius.card)
        }
    }
}

struct DockDivider: View {
    var body: some View { Divider().frame(height: 26) }
}

struct UndoRedoButtons: View {
    @ObservedObject var c: EditorController

    var body: some View {
        HStack(spacing: 0) {
            SymbolButton("Undo (⌘Z)", symbol: "arrow.uturn.backward", help: "Takes back your last change.", style: .bar()) { c.undo() }
                .disabled(!c.canUndo)
            SymbolButton("Redo (⇧⌘Z)", symbol: "arrow.uturn.forward", help: "Brings back what you undid.", style: .bar()) { c.redo() }
                .disabled(!c.canRedo)
        }
    }
}

struct ToolPalette: View {
    @ObservedObject var c: EditorController

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ToolGroup.visible) { group in
                ToolTile(group.title, help: group.tooltip, active: group.tools.contains(c.mode.choice)) { c.pick(group) } icon: {
                    // Pixels or a drop say how it hides, not that it does.
                    Image(systemName: group == .hide ? "eye.slash" : c.tool(for: group)?.symbol ?? "")
                }
            }
        }
    }
}

/// A button of the drawing toolbar: a symbol with its name under it.
struct ToolTile<Icon: View>: View {
    static var size: CGSize { CGSize(width: 52, height: 44) }

    private let title: String
    private let help: String
    private let active: Bool
    private let action: () -> Void
    private let icon: Icon

    init(_ title: String, help: String, active: Bool = false, action: @escaping () -> Void, @ViewBuilder icon: () -> Icon) {
        self.title = title
        self.help = help
        self.active = active
        self.action = action
        self.icon = icon()
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: Space.xxs) {
                icon.font(.system(size: 15, weight: .medium)).frame(height: 20)
                Text(title).font(.system(size: 10, weight: .medium)).lineLimit(1).fixedSize()
            }
            .frame(width: Self.size.width, height: Self.size.height)
        }
        .buttonStyle(HUDButtonStyle(.tool(active: active)))
        .help(help)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

// MARK: - Window toolbar

/// What happens to the finished picture. Copy for AI is the main action.
struct EditorActions: View {
    @ObservedObject var c: EditorController

    var body: some View {
        GlassEffectContainer(spacing: GlassMetrics.containerSpacing) {
            HStack(spacing: GlassMetrics.gap) {
                GlassCapsuleButton(title: "Redact", systemImage: "eye.slash") { c.redactSensitiveInfo() }
                    .disabled(c.isRedacting)
                    .help(title: "Redact Sensitive Info", "Pixelates emails, phone numbers, cards, IBANs, keys, IPs and faces.")
                // The same title on and off: the toolbar measures its buttons once.
                GlassCapsuleButton(title: "Look", systemImage: "photo.artframe") { c.toggleBackground() }
                    .accessibilityValue(c.state.background.enabled ? "On" : "Off")
                    .help(title: "Look", "Puts the screenshot on a background, with rounded corners, a shadow, a border, perspective and blur, ready to post. Click again to take it all off.")
                more
                DragThumb(controller: c)
                    .frame(width: 44, height: 30)
                GlassIconButton(systemImage: "square.and.arrow.up",
                                help: Tooltip.text("Share", "Sends the edited image with AirDrop, Messages, Mail and more. Hides sensitive info first if Settings > Screenshots says so.")) {
                    c.share()
                }
                GlassIconButton(systemImage: "doc.on.doc",
                                help: Tooltip.text("Copy (⌘C)", Prefs[Pref.editorCloseAfterCopy]
                                    ? "Puts the edited image on the clipboard, saves it and closes the editor."
                                    : "Puts the edited image on the clipboard without closing the editor.")) { c.copyImage() }
                GlassCapsuleButton(title: "Done") { c.save() }
                    .help(title: "Done (⌘S or Return)", "Saves your edits into the capture and closes the editor.")
                GlassCapsuleButton(title: "Copy for AI", systemImage: "sparkles", isProminent: true) { c.copyForAI() }
                    .help(title: "Copy for AI (⇧⌘C)", "Copies the edited image with its context for Claude, ChatGPT or Cursor: the app and page it came from, your notes on annotations and the text in it. Hides sensitive info first if Settings > Screenshots says so.")
            }
        }
        .padding(.horizontal, Space.xxs)
    }

    private var more: some View {
        Menu {
            Button("Save As…") { c.saveAs() }
            Divider()
            Button("Resize Image…") { c.sheet = .resizeImage }
            Button("Resize Canvas…") { c.sheet = .resizeCanvas }
            Button("Reset Crop") { c.resetCrop() }
                .disabled(c.state.cropRect == c.source.bounds)
            Divider()
            Button("Actual Size") { c.zoomActual() }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: GlassMetrics.symbolSize, weight: .semibold))
                .foregroundStyle(Palette.label)
                .frame(width: GlassMetrics.buttonSize, height: GlassMetrics.buttonSize)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .glassEffect(.regular.interactive(), in: .circle)
        .help(title: "More", "Save As, resize the image or canvas, reset the crop, actual size.")
    }
}

/// A slider whose whole drag is one undo step. `apply` changes the document without committing; the controller
/// publishes at commit, so while the slider drags it publishes itself, at most 30 times a second, for the values
/// the options bar shows.
struct EditSlider: View {
    @ObservedObject var c: EditorController
    let value: Double
    let range: ClosedRange<Double>
    let apply: (Double) -> Void
    @State private var before: EditorController.Checkpoint?
    @State private var publishScheduled = false

    var body: some View {
        Slider(value: Binding(get: { value }, set: change), in: range) { editing in
            if editing {
                before = c.checkpoint()
            } else if let before {
                self.before = nil
                c.commit(since: before)
                c.focusCanvas()
            }
        }
    }

    /// A change outside a drag (the keyboard, a click on the track) is a step of its own.
    private func change(_ newValue: Double) {
        guard before == nil else {
            apply(newValue)
            publishSoon()
            return
        }
        let start = c.checkpoint()
        apply(newValue)
        c.commit(since: start)
    }

    private func publishSoon() {
        guard !publishScheduled else { return }
        publishScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 30) { [c] in
            publishScheduled = false
            c.notify()
        }
    }
}

// MARK: - Zoom

struct ZoomControls: View {
    @ObservedObject var c: EditorController

    var body: some View {
        HStack(spacing: 0) {
            SymbolButton("Zoom out (⌘-)", symbol: "minus", help: "Shows more of the image. Edits are unaffected.", style: .bar()) { c.zoomOut() }
            Button { c.zoomFit() } label: {
                Text("\(c.zoomPercent)%")
                    .font(.dsNumeric)
                    .foregroundStyle(Palette.label)
                    .frame(width: 42)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(title: "Fit to window (⌘0)", "Shows the whole image. Click to reset the zoom.")
            SymbolButton("Zoom in (⌘+)", symbol: "plus", help: "For precise placement. Edits are unaffected.", style: .bar()) { c.zoomIn() }
        }
    }
}

// MARK: - Drag out

struct DragThumb: NSViewRepresentable {
    let controller: EditorController

    func makeNSView(context: Context) -> DragThumbView { DragThumbView(controller: controller) }
    func updateNSView(_ nsView: DragThumbView, context: Context) {}
}

/// A small preview of the image. Dragging it out hands the flattened picture to any app as a file.
@MainActor
final class DragThumbView: NSView, NSDraggingSource {
    private let controller: EditorController
    private let thumbnail: NSImage
    private var dragging = false

    init(controller: EditorController) {
        self.controller = controller
        thumbnail = controller.source.thumbnail(maxPixels: 160)
        super.init(frame: NSRect(x: 0, y: 0, width: 44, height: 30))
        toolTip = Tooltip.text("Drag out", "Drag the finished image straight into any app, chat or folder.")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var intrinsicContentSize: NSSize { NSSize(width: 44, height: 30) }

    override func draw(_ dirtyRect: NSRect) {
        let area = bounds.insetBy(dx: 1, dy: 1)
        let size = thumbnail.size
        guard size.width > 0, size.height > 0 else { return }
        let scale = min(area.width / size.width, area.height / size.height)
        let target = NSRect(x: area.midX - size.width * scale / 2, y: area.midY - size.height * scale / 2,
                            width: size.width * scale, height: size.height * scale)
        let path = NSBezierPath(roundedRect: target, xRadius: 4, yRadius: 4)
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        thumbnail.draw(in: target)
        NSGraphicsContext.restoreGraphicsState()
        NSColor.separatorColor.setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) { dragging = false }

    /// A file promise: the image is encoded and written only when the receiver asks for it, on `writeQueue`.
    override func mouseDragged(with event: NSEvent) {
        guard !dragging, let export = controller.dragExport() else { return }
        dragging = true
        let provider = NSFilePromiseProvider(fileType: export.type.identifier, delegate: self)
        provider.userInfo = export
        let item = NSDraggingItem(pasteboardWriter: provider)
        item.setDraggingFrame(bounds, contents: thumbnail)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
}

extension DragThumbView: NSFilePromiseProviderDelegate {
    private nonisolated static let writeQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        return queue
    }()

    nonisolated func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        (provider.userInfo as? FlattenedImage)?.name ?? "Screenshot.png"
    }

    nonisolated func filePromiseProvider(_ provider: NSFilePromiseProvider, writePromiseTo url: URL,
                                         completionHandler: @escaping (Error?) -> Void) {
        guard let data = (provider.userInfo as? FlattenedImage)?.encoded() else {
            return completionHandler(CocoaError(.fileWriteUnknown))
        }
        do {
            try data.write(to: url, options: .atomic)
            completionHandler(nil)
        } catch {
            completionHandler(error)
        }
    }

    nonisolated func operationQueue(for provider: NSFilePromiseProvider) -> OperationQueue { Self.writeQueue }
}
