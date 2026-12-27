import AppKit
import Combine
import SwiftUI

/// The annotation editor. One window per open capture.
@MainActor
enum AnnotationEditor {
    /// Owns each window's toolbar delegate and key monitor; `WindowPresenter` owns the windows.
    private static var editors: [UUID: EditorWindow] = [:]

    static func windowID(for item: CaptureItem) -> String { "editor-\(item.id.uuidString)" }

    static func open(_ item: CaptureItem) {
        // A GIF would be flattened to its first frame and saved as PNG bytes over the animation.
        guard item.kind == .image else { return }
        if WindowPresenter.shared.focus(windowID(for: item)) { return }
        guard let controller = controller(for: item) else {
            Feedback.failure("Screenme could not open \(item.url.lastPathComponent)", duration: 3.2)
            return
        }
        open(controller)
    }

    /// Opens the window on a document already being edited, with its drawings and undo history (`AreaMarkup`).
    static func open(_ controller: EditorController) {
        // The same capture may have been opened from the Library meanwhile: the document being drawn on is the one to keep.
        WindowPresenter.shared.close(windowID(for: controller.item))
        let id = controller.item.id
        editors[id] = EditorWindow(controller: controller) { editors[id] = nil }
    }

    /// The document for a capture. One saved from the editor before opens as it was captured,
    /// with its annotations live again (`EditSidecar`). Nil when the image cannot be read.
    static func controller(for item: CaptureItem) -> EditorController? {
        let saved = EditSidecar.load(for: item.url)
        guard let source = ImageSource.load(url: saved?.original ?? item.url) else { return nil }
        return EditorController(item: item, source: source, saved: saved?.state)
    }

    /// Room for the title and every action in the window's toolbar: AppKit hides the ones that do not fit.
    /// Wide enough for the tools beside the look card too.
    static let minimumSize = CGSize(width: 1040, height: 640)

    static func toolbarItem<V: View>(_ identifier: NSToolbarItem.Identifier, _ view: V) -> NSToolbarItem {
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        host.translatesAutoresizingMaskIntoConstraints = false
        host.widthAnchor.constraint(equalToConstant: ceil(size.width)).isActive = true
        host.heightAnchor.constraint(equalToConstant: max(ceil(size.height), 28)).isActive = true
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.view = host
        item.isBordered = false
        return item
    }
}

/// Owns the window and its toolbar for one capture.
@MainActor
private final class EditorWindow: NSObject, EditorHost, NSWindowDelegate, NSToolbarDelegate {
    private let controller: EditorController
    let window: NSWindow
    private var keyMonitor: Any?
    private var closeObserver: NSObjectProtocol?
    private var changes: AnyCancellable?
    private let onClose: () -> Void

    private static let actions = NSToolbarItem.Identifier("screenme.editor.actions")

    init(controller: EditorController, onClose: @escaping () -> Void) {
        self.controller = controller
        self.onClose = onClose

        let visible = WindowPresenter.activeScreen?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        let imageSize = CGSize(width: controller.source.size.width / controller.unit, height: controller.source.size.height / controller.unit)
        let minimum = AnnotationEditor.minimumSize
        // Around the picture: a margin, the toolbar, and the tools under it.
        let size = CGSize(width: max(minimum.width, min(imageSize.width + 120, visible.width * 0.92)),
                          height: max(minimum.height, min(imageSize.height + 260, visible.height * 0.9)))

        window = WindowPresenter.shared.show(AnnotationEditor.windowID(for: controller.item),
                                             title: controller.item.url.lastPathComponent,
                                             size: size,
                                             style: [.titled, .closable, .miniaturizable, .resizable],
                                             sizingOptions: []) {
            EditorRootView(c: controller)
        }
        super.init()

        if controller.reopened { window.subtitle = "Saved marks can still be edited" }
        window.delegate = self
        controller.host = self

        let toolbar = NSToolbar(identifier: "screenme.editor.toolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified

        window.contentMinSize = minimum
        window.setContentSize(size)
        WindowPresenter.center(window)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let consumed = MainActor.assumeIsolated { self.handle(event) }
            return consumed ? nil : event
        }
        closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.teardown() }
        }
        changes = controller.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.syncEditedDot() }
        }
        syncEditedDot()
    }

    private func syncEditedDot() {
        window.isDocumentEdited = controller.isDirty
    }

    private func teardown() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        changes = nil
        controller.canvas = nil
        onClose()
    }

    // MARK: Keyboard

    /// Returns true when the event was used and must not travel on.
    private func handle(_ event: NSEvent) -> Bool {
        guard event.window === window, let action = controller.command(for: event) else { return false }
        action()
        return true
    }

    // MARK: EditorHost

    var copyFinishes: Bool { Prefs[Pref.editorCloseAfterCopy] }

    func finished(copied: Bool) {
        if !copied, Prefs[Pref.afterShotCopy] { Clipboard.copyImage(at: controller.item.url) }
        window.close()
    }

    func close() { window.performClose(nil) }

    // MARK: NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        controller.windowShouldClose(sender)
    }

    func windowDidResignKey(_ notification: Notification) {
        controller.canvas?.spaceDown = false
    }

    // MARK: NSToolbarDelegate

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.actions]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.actions, .flexibleSpace]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        itemIdentifier == Self.actions ? AnnotationEditor.toolbarItem(itemIdentifier, EditorActions(c: controller)) : nil
    }
}
