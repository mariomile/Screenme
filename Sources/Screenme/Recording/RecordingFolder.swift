import AVFoundation

/// The hidden folder a recording is written in, `Sidecar.tracks` of the capture it becomes.
///
/// While it runs, the folder holds the finished-looking video (`video.mp4`: cursor, camera and highlights in the picture)
/// and its events. When it is final, the video moves out and becomes the capture; what is left are the separate tracks for
/// the video editor, or nothing, and then the folder goes. So a folder that still has its video was cut off by a crash or a quit,
/// and `recover` finishes it: every movie is written in fragments that can be read without the end of the file.
struct RecordingFolder {
    /// Where the finished recording goes.
    let capture: URL
    /// While this copy of Screenme writes or finishes the recording.
    private var lock: Lock?

    init(capture: URL) {
        self.capture = capture
    }

    var url: URL { Sidecar.tracks.url(for: capture) }

    var video: URL { url.appendingPathComponent("video.mp4") }
    var events: URL { url.appendingPathComponent("events.json") }
    var screen: URL { url.appendingPathComponent(RecordingFiles.screen) }
    var camera: URL { url.appendingPathComponent(RecordingFiles.camera) }
    var input: URL { url.appendingPathComponent(RecordingFiles.input) }
    var manifest: URL { url.appendingPathComponent(RecordingFiles.manifest) }

    /// Held for as long as the recording runs, by the system: a crash lets go of it.
    final class Lock {
        private let descriptor: Int32

        init?(_ folder: URL) {
            descriptor = open(folder.path, O_RDONLY)
            guard descriptor >= 0 else { return nil }
            guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
                Darwin.close(descriptor)
                return nil
            }
        }

        deinit { Darwin.close(descriptor) }
    }

    /// A new folder, held by this copy of Screenme until the last use of the value it returns. Throws when there is one already.
    @discardableResult
    static func create(for capture: URL) throws -> RecordingFolder {
        var folder = RecordingFolder(capture: capture)
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: false)
        folder.lock = Lock(folder.url)
        return folder
    }

    /// Whether the video can be played, also when it was never finished.
    func hasVideo() async -> Bool {
        guard let duration = try? await AVURLAsset(url: video).load(.duration) else { return false }
        return duration > .zero
    }

    func remove() { try? FileManager.default.removeItem(at: url) }

    /// Moves the video out as the capture. With no separate screen track nothing else is worth keeping.
    /// The events were written for a crash: the capture has its own (`RecordingEvents.record`).
    func deliver() throws {
        try FileManager.default.moveItem(at: video, to: capture)
        try? FileManager.default.removeItem(at: events)
        if !FileManager.default.fileExists(atPath: screen.path) { remove() }
    }

    func write(_ manifest: CaptureManifest) {
        try? CaptureManifest.encoder.encode(manifest).write(to: self.manifest, options: .atomic)
    }

    func write(_ input: PointerCaptureFile) {
        try? CaptureManifest.encoder.encode(input).write(to: self.input, options: .atomic)
    }

    /// Fills in what is only known at the end: how long it is, and the camera's size when there is one.
    func completeManifest(marks: [CaptureManifest.Mark]) async {
        guard let data = try? Data(contentsOf: manifest),
              var manifest = try? CaptureManifest.decoder.decode(CaptureManifest.self, from: data) else { return }
        manifest.duration = await (try? AVURLAsset(url: screen).load(.duration).seconds) ?? 0
        if let track = try? await AVURLAsset(url: camera).loadTracks(withMediaType: .video).first,
           let size = try? await track.load(.naturalSize) {
            manifest.cameraWidth = Int(size.width)
            manifest.cameraHeight = Int(size.height)
            // The camera's file starts with the screen's (`StreamRecorder`).
            manifest.cameraLeadIn = 0
        }
        manifest.marks = marks
        write(manifest)
    }

    // MARK: For the video editor

    /// The folder the video editor opens for `capture`. A recording without separate tracks (an older one, or one too big
    /// for them) gets a folder with the video itself as its screen, a copy that takes no space on the disk.
    static func forEditing(_ capture: URL, events: RecordingEvents?) async throws -> RecordingFolder {
        let existing = RecordingFolder(capture: capture)
        if FileManager.default.fileExists(atPath: existing.screen.path) { return existing }
        let video = AVURLAsset(url: capture)
        guard let track = try await video.loadTracks(withMediaType: .video).first else { throw ScreenmeError.recordingFailed }
        var manifest = CaptureManifest()
        let size = try await track.load(.naturalSize)
        (manifest.pixelWidth, manifest.pixelHeight) = (Int(size.width), Int(size.height))
        // The file does not say whose sound it is: with any sound, the editor offers a transcript.
        manifest.includesMicrophone = try await !video.loadTracks(withMediaType: .audio).isEmpty
        existing.remove()
        let folder = try create(for: capture)
        do {
            if let events {
                folder.write(PointerCaptureFile(events))
                manifest.pixelScale = size.width / events.width
                manifest.marks = events.marks
            }
            folder.write(manifest)
            try FileManager.default.copyItem(at: capture, to: folder.screen)
        } catch {
            folder.remove()
            throw error
        }
        return folder
    }

    // MARK: After a crash

    /// Finishes the recordings a crash cut off in `folder`, oldest first. A folder with nothing to play and no capture
    /// beside it (cut off in its first moments, or its capture was deleted in Finder) goes to the Trash.
    static func recover(in folder: URL, moveToTrash: (URL) throws -> Void = Sidecar.moveToTrash) async -> [CaptureItem] {
        let suffix = "." + RecordingFiles.folderExtension
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix(".") && $0.hasSuffix(suffix) }
        var recovered: [CaptureItem] = []
        for name in names.sorted() {
            var recording = RecordingFolder(capture: folder.appendingPathComponent(String(name.dropFirst().dropLast(suffix.count))))
            // Another copy of Screenme may be recording right now.
            guard let lock = Lock(recording.url) else { continue }
            recording.lock = lock
            guard await recording.hasVideo() else {
                if !FileManager.default.fileExists(atPath: recording.capture.path) { try? moveToTrash(recording.url) }
                continue
            }
            let started = try? recording.video.resourceValues(forKeys: [.creationDateKey]).creationDate
            let events = try? JSONDecoder().decode(RecordingEvents.self, from: Data(contentsOf: recording.events))
            guard (try? recording.deliver()) != nil else { continue }
            await recording.completeManifest(marks: events?.marks ?? [])
            // Written when a recording stops, which this one never did: without it the editor has no pointer to draw.
            if let events, FileManager.default.fileExists(atPath: recording.screen.path) { recording.write(PointerCaptureFile(events)) }
            if let events { await RecordingEvents.record(events, for: recording.capture) }
            recovered.append(CaptureItem(url: recording.capture, kind: .video, date: started ?? Date()))
        }
        return recovered
    }
}
