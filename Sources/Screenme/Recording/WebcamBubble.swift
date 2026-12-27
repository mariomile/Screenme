import AppKit
@preconcurrency import AVFoundation

/// A round, draggable camera preview. ScreenCaptureKit films the window itself for the video; for the video editor the
/// camera's own pictures go to a file (`film(into:)`).
@MainActor
final class WebcamBubble {
    let panel: FloatingPanel
    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private var frames: CameraFrames?
    private let bubble: BubbleView
    private(set) var size: WebcamSize
    /// Called when the user picks a size from the bubble's own menu.
    var onResize: ((WebcamSize) -> Void)?

    /// Returns nil when no camera can be opened.
    init?(near area: CGRect, size: WebcamSize, deviceID: String) {
        let device = (deviceID.isEmpty ? nil : AVCaptureDevice(uniqueID: deviceID)) ?? AVCaptureDevice.default(for: .video)
        guard let device, let input = try? AVCaptureDeviceInput(device: device) else { return nil }
        session.beginConfiguration()
        session.sessionPreset = .high
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            return nil
        }
        session.addInput(input)
        output.alwaysDiscardsLateVideoFrames = true
        if session.canAddOutput(output) { session.addOutput(output) }
        // As in the preview: people expect to see themselves as in a mirror.
        if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        session.commitConfiguration()

        self.size = size
        let screen = NSScreen.at(CGPoint(x: area.midX, y: area.midY))
        let visible = screen.visibleFrame
        let diameter = size.diameter
        let margin: CGFloat = 24
        var origin = CGPoint(x: area.minX + margin, y: area.minY + margin)
        origin.x = min(max(origin.x, visible.minX), visible.maxX - diameter)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - diameter)
        let frame = CGRect(origin: origin, size: CGSize(width: diameter, height: diameter))

        panel = FloatingPanel(frame: frame, level: .statusBar)
        panel.isMovableByWindowBackground = true
        bubble = BubbleView(frame: CGRect(origin: .zero, size: frame.size), session: session)
        panel.contentView = bubble
        bubble.onResize = { [weak self] size in
            self?.setSize(size)
            self?.onResize?(size)
        }
        bubble.currentSize = { [weak self] in self?.size ?? .medium }

        let session = session
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
    }

    func show() { panel.present() }

    /// Hands every picture to `recorder` from now on, in place of the recorder before it.
    func film(into recorder: StreamRecorder) {
        let frames = CameraFrames(recorder, session: session)
        output.setSampleBufferDelegate(frames, queue: recorder.queue)
        self.frames = frames
    }

    func setSize(_ size: WebcamSize) {
        self.size = size
        Prefs[Pref.recordingWebcamSize] = size
        let diameter = size.diameter
        let center = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
        let frame = CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
        panel.setFrame(frame, display: true, animate: true)
    }

    func close() {
        let session = session
        DispatchQueue.global(qos: .userInitiated).async { session.stopRunning() }
        panel.dismiss()
    }
}

/// The camera's pictures, stamped with the clock the screen uses.
private final class CameraFrames: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private weak var recorder: StreamRecorder?
    private let session: AVCaptureSession

    init(_ recorder: StreamRecorder, session: AVCaptureSession) {
        self.recorder = recorder
        self.session = session
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        let taken = sample.presentationTimeStamp
        // Asked each time: the session has its clock only once the camera runs.
        let time = session.synchronizationClock.map { CMSyncConvertTime(taken, from: $0, to: CMClockGetHostTimeClock()) } ?? taken
        if let stamped = sample.shifted(by: CMTimeSubtract(taken, time)) { recorder?.cameraFrame(stamped) }
    }
}

enum WebcamSize: String, CaseIterable, Identifiable {
    case small, medium, large

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var diameter: CGFloat {
        switch self {
        case .small: 120
        case .medium: 180
        case .large: 260
        }
    }
}

private final class BubbleView: NSView {
    var onResize: ((WebcamSize) -> Void)?
    var currentSize: (() -> WebcamSize)?
    private let previewLayer: AVCaptureVideoPreviewLayer
    private let ring = CALayer()

    init(frame: NSRect, session: AVCaptureSession) {
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false

        previewLayer.videoGravity = .resizeAspectFill
        previewLayer.masksToBounds = true
        if let connection = previewLayer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        layer?.addSublayer(previewLayer)

        ring.borderColor = NSColor.white.withAlphaComponent(0.95).cgColor
        ring.borderWidth = 3
        layer?.addSublayer(ring)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.frame = bounds
        previewLayer.cornerRadius = bounds.width / 2
        ring.frame = bounds
        ring.cornerRadius = bounds.width / 2
        CATransaction.commit()
        window?.invalidateShadow()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        for size in WebcamSize.allCases {
            let item = NSMenuItem(title: size.title, action: #selector(pick(_:)), keyEquivalent: "")
            item.representedObject = size.rawValue
            item.target = self
            item.state = currentSize?() == size ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    @objc private func pick(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let size = WebcamSize(rawValue: raw) else { return }
        onResize?(size)
    }
}
