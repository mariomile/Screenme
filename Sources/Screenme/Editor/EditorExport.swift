import AppKit
import UniformTypeIdentifiers

/// Turning the document into pixels and files: Done, Copy, Save As, drag out, and the save prompt on close.
extension EditorController {
    // MARK: Output

    /// Pixels for the current document in the file's own format family.
    private func flatten(_ state: EditState, for url: URL) -> (CGImage, UTType)? {
        let jpeg = ImageFormat(of: url) == .jpg
        guard let image = EditorRenderer.flatten(state: state, source: source, opaque: jpeg) else { return nil }
        return (image, jpeg ? .jpeg : .png)
    }

    private func encode(_ image: CGImage, as type: UTType) -> Data? {
        flattened(image, as: type).encoded()
    }

    private func flattened(_ image: CGImage, as type: UTType) -> FlattenedImage {
        FlattenedImage(image: image, type: type, dpi: 72 * unit * state.outputScale,
                       jpegQuality: Prefs[Pref.jpegQuality], name: item.url.lastPathComponent)
    }

    /// The document flattened for a drag out. Encoding waits until the receiver asks for the file, off the main thread.
    func dragExport() -> FlattenedImage? {
        canvas?.finishTextEditing()
        guard let (image, type) = flatten(state, for: item.url) else { return nil }
        return flattened(image, as: type)
    }

    /// Done: flattens, overwrites the capture file in place, tells the rest of the app, then the host.
    func save() { saveAndFinish(copied: false) }

    /// Saves and tells the host, or says what went wrong and goes on. The host is the one asked: the document may have
    /// moved to the editor window while the capture was still being written.
    private func saveAndFinish(copied: Bool) {
        Task { [host] in
            do {
                try await saveToCapture()
                host?.finished(copied: copied)
            } catch {
                Feedback.alert("Screenme could not save the image: \(error.localizedDescription)", over: host?.window)
            }
        }
    }

    /// Copies the flattened image. When the host says so (`copyFinishes`) it also saves and finishes, like Done.
    func copyImage() {
        canvas?.finishTextEditing()
        guard let image = EditorRenderer.flatten(state: state, source: source, opaque: false),
              let data = encode(image, as: .png) else { return Self.couldNotDraw() }
        let board = NSPasteboard.general
        board.clearContents()
        board.setData(data, forType: .png)
        CaptureAction.copy.confirm()
        if host?.copyFinishes == true { saveAndFinish(copied: true) }
    }

    /// Copy for AI: the edited image, with the notes on annotations in the text. The text names a file
    /// holding exactly what was copied (redacted with "Hide sensitive info when sharing"). When the host says so (`copyFinishes`) it also saves and finishes.
    func copyForAI() {
        canvas?.finishTextEditing()
        CaptureContexts.setNotes(notes, for: item.url)
        Task {
            guard let (state, covered) = await shareableState() else { return }
            guard let image = EditorRenderer.flatten(state: state, source: source, opaque: false),
                  let png = encode(image, as: .png), let file = shareFile(of: state) else { return Self.couldNotDraw() }
            guard let hidden = await AIClipboard.copy(image: image, png: png, path: file, captureURL: item.url,
                                                      unit: source.unit * state.outputScale) else {
                Feedback.failure("Could not read the text")
                return
            }
            CaptureAction.copyForAI.confirm(hidden: covered + hidden)
            if host?.copyFinishes == true { saveAndFinish(copied: true) }
        }
    }

    /// Copies the text in the picture as it looks now, so what was hidden or cropped away stays out. With text found it
    /// finishes like the other copies when the host says so; without, the user stays.
    func copyText() {
        canvas?.finishTextEditing()
        guard let image = EditorRenderer.flatten(state: state, source: source, opaque: false) else { return Self.couldNotDraw() }
        Task {
            guard await CaptureAction.copyText(in: image), host?.copyFinishes == true else { return }
            saveAndFinish(copied: true)
        }
    }

    /// The notes on annotations, in drawing order, each naming what it points at for an AI reading the image.
    var notes: [String] {
        var counter = 0
        let crop = state.cropRect
        return state.annotations.compactMap { a in
            if a.kind == .counter { counter += 1 }
            let note = a.note.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !note.isEmpty else { return nil }
            if a.kind == .counter { return "Marker \(counter): \(note)" }
            let box = a.bounds(unit: unit)
            let column = ["left", "center", "right"][min(2, max(0, Int((box.midX - crop.minX) / crop.width * 3)))]
            let row = ["top", "middle", "bottom"][min(2, max(0, Int((box.midY - crop.minY) / crop.height * 3)))]
            let place = row == "middle" && column == "center" ? "center" : "\(row) \(column)"
            return "\(a.kind.traits.title) at the \(place): \(note)"
        }
    }

    private struct RenderFailed: LocalizedError {
        let errorDescription: String? = "the image could not be rendered."
    }

    /// Saves the document in the capture's edit sidecar, overwrites the capture file with it flattened,
    /// and tells the rest of the app. A fresh capture nothing was drawn on stays as it is; a reopened one is always
    /// written, in case its last save reached the sidecar but not the capture.
    func saveToCapture() async throws {
        canvas?.finishTextEditing()
        if mode.crop != nil { applyCrop() }
        _ = try await file?.value
        guard isDirty || reopened else { return }
        guard let (image, type) = flatten(state, for: item.url), let data = encode(image, as: type) else { throw RenderFailed() }
        try EditSidecar.save(state, flattened: data, to: item.url)
        markSaved()
        CaptureContexts.setNotes(notes, for: item.url)
        NotificationCenter.default.post(name: .captureUpdated, object: item.url)
    }


    func saveAs() {
        canvas?.finishTextEditing()
        guard let window = host?.window else { return }
        let panel = NSSavePanel()
        panel.directoryURL = Storage.saveDirectory
        panel.canCreateDirectories = true
        let stem = (item.fileName as NSString).deletingPathExtension
        let startJPEG = ImageFormat(of: item.url) == .jpg
        panel.allowedContentTypes = [startJPEG ? .jpeg : .png]
        panel.nameFieldStringValue = "\(stem).\(startJPEG ? "jpg" : "png")"

        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 120, height: 26), pullsDown: false)
        popup.addItems(withTitles: ["PNG", "JPEG"])
        popup.selectItem(at: startJPEG ? 1 : 0)
        let label = NSTextField(labelWithString: "Format:")
        let row = NSStackView(views: [label, popup])
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        panel.accessoryView = row
        let handler = FormatPopupHandler(panel: panel, stem: stem)
        popup.target = handler
        popup.action = #selector(FormatPopupHandler.changed(_:))

        panel.beginSheetModal(for: window) { [weak self] response in
            withExtendedLifetime(handler) {}
            guard response == .OK, let url = panel.url, let self else { return }
            let jpeg = popup.indexOfSelectedItem == 1
            guard let image = EditorRenderer.flatten(state: self.state, source: self.source, opaque: jpeg),
                  let data = self.encode(image, as: jpeg ? .jpeg : .png) else { return Self.couldNotDraw() }
            do {
                try data.write(to: url, options: .atomic)
                CaptureAction.saveAs.confirm(savedTo: url)
            } catch {
                Feedback.alert("Screenme could not save the image: \(error.localizedDescription)", over: window)
            }
        }
    }

    /// A temporary copy of the flattened image named like the capture (`TemporaryCopies`), for Share and for the
    /// file Copy for AI names in its text. Each one overwrites the last.
    private func shareFile(of state: EditState) -> URL? {
        guard let (image, type) = flatten(state, for: item.url), let data = encode(image, as: type) else { return nil }
        return TemporaryCopies.write(data, named: item.fileName)
    }

    /// Opens the share menu for the edited image.
    func share() {
        canvas?.finishTextEditing()
        guard let place = Share.anchor() else { return }
        Task {
            guard let (state, covered) = await shareableState() else { return }
            guard let url = shareFile(of: state) else { return Self.couldNotDraw() }
            Share.show(url, at: place, alreadyHidden: covered)
        }
    }

    /// The document to share, and how many items were covered in it. With "Hide sensitive info when sharing" the info is
    /// looked for in the image as captured: turned or blurred, a person can still read what text recognition cannot.
    /// What is shared is checked again as it looks. Nil, with the reason on screen, when the image could not be checked.
    private func shareableState() async -> (EditState, Int)? {
        let state = state
        guard Prefs[Pref.hideSensitiveWhenSharing] else { return (state, 0) }
        do {
            return try await Redaction.hidingSensitive(in: state, source: source)
        } catch {
            Feedback.failure(error.localizedDescription, duration: 3.2)
            return nil
        }
    }

    private static func couldNotDraw() { Feedback.failure("The image could not be rendered") }

    // MARK: Closing

    /// Asks what to do with unsaved edits. Returns true when the window may close right away.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        canvas?.finishTextEditing()
        guard isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Do you want to save the changes to this screenshot?"
        alert.informativeText = "Your annotations will be lost if you don't save."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: sender) { [weak self] response in
            guard let self else { return }
            switch response {
            case .alertFirstButtonReturn:
                self.save()
            case .alertSecondButtonReturn:
                self.markSaved()
                sender.close()
            default:
                break
            }
        }
        return false
    }
}

/// Flattened pixels and how to encode them. Immutable, so a drag out can encode it on its own queue.
struct FlattenedImage: @unchecked Sendable {
    let image: CGImage
    let type: UTType
    let dpi: CGFloat
    let jpegQuality: Double
    /// The file name a drag out offers.
    let name: String

    func encoded() -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        var properties: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
        if type == .jpeg { properties[kCGImageDestinationLossyCompressionQuality] = jpegQuality }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

/// Keeps the save panel's file extension in step with the format popup.
@MainActor
final class FormatPopupHandler: NSObject {
    private let panel: NSSavePanel
    private let stem: String

    init(panel: NSSavePanel, stem: String) {
        self.panel = panel
        self.stem = stem
    }

    @objc func changed(_ sender: NSPopUpButton) {
        let jpeg = sender.indexOfSelectedItem == 1
        panel.allowedContentTypes = [jpeg ? .jpeg : .png]
        let current = panel.nameFieldStringValue as NSString
        let base = current.deletingPathExtension.isEmpty ? stem : current.deletingPathExtension
        panel.nameFieldStringValue = "\(base).\(jpeg ? "jpg" : "png")"
    }
}
