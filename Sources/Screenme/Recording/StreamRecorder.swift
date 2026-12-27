import AVFoundation
import CoreMedia
import ScreenCaptureKit

/// Films a recording into its folder. `PauseTimeline` drops what is captured while paused and moves every later sample
/// back by the pause length.
///
/// The video people get is filmed as it should look. When the setup has a `separate` one, the screen is filmed a second
/// time without the cursor, the camera and the highlights, and the camera into a file of its own, for the video editor.
/// Both are encoded as they come, so there is nothing to wait for at the end. All files start together, and a problem
/// with the separate ones never touches the video.
///
/// All mutable state lives on `queue`; ScreenCaptureKit and the camera deliver samples there too.
final class StreamRecorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    struct Setup {
        var video: CaptureSetup
        /// The screen for the video editor. Nil records only the video.
        var separate: CaptureSetup?
    }

    let folder: RecordingFolder
    private(set) var setup: Setup

    /// Called on an arbitrary thread when the stream stops on its own or the writer fails.
    var onFailure: (@Sendable (Error) -> Void)?

    let queue = DispatchQueue(label: "dev.mariomiletta.screenme.recorder", qos: .userInitiated)
    private let quality: VideoQuality
    private var stream: SCStream?
    private var separateStream: SCStream?
    private let videoTracks: [MovieFile.Track]

    private enum Phase {
        case awaitingFirstFrame
        case writing(MovieFile)
        case finished
        case failed
    }

    // Queue-confined state.
    private var phase = Phase.awaitingFirstFrame
    private var timeline = PauseTimeline(start: .zero)
    /// The newest pictures, shown again on resume: screens that stay still send no frames.
    private var latestVideo: CMSampleBuffer?
    private var latestScreen: CMSampleBuffer?
    /// What the screen's file will hold. Empty: there are no separate tracks, or no longer.
    private var screenTracks: [MovieFile.Track]
    private var screenStopped: CMTime?
    private var screen: MovieFile?
    private var camera: MovieFile?

    init(folder: RecordingFolder, setup: Setup, quality: VideoQuality) throws {
        self.folder = folder
        self.setup = setup
        self.quality = quality
        func tracks(_ screen: CaptureSetup, codec: VideoCodec) -> [MovieFile.Track] {
            let config = setup.video.configuration
            return [MovieFile.video(width: screen.width, height: screen.height, fps: screen.fps, quality: quality, codec: codec)]
                + (config.capturesAudio ? [MovieFile.audio(.audio)] : []) + (config.captureMicrophone ? [MovieFile.audio(.microphone)] : [])
        }
        videoTracks = tracks(setup.video, codec: .h264)
        // Only the editor reads it, and HEVC leaves the encoder more room for the video.
        screenTracks = setup.separate.map { tracks($0, codec: .hevc) } ?? []
        super.init()
    }

    // MARK: Lifecycle

    func start() async throws {
        let stream = SCStream(filter: setup.video.filter, configuration: setup.video.configuration, delegate: self)
        for track in videoTracks { try stream.addStreamOutput(self, type: track.type, sampleHandlerQueue: queue) }
        self.stream = stream
        if let separate = setup.separate {
            // First, so its picture is there when the video starts. Without it there is still a recording.
            let screen = SCStream(filter: separate.filter, configuration: separate.configuration, delegate: self)
            separateStream = screen
            do {
                try screen.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
                try await screen.startCapture()
            } catch {
                queue.async { self.dropTracks() }
            }
        }
        try await stream.startCapture()
    }

    /// Films something else from now on, at the same output size: a window recording that starts filming the
    /// drawing overlay. Read from and called on the main actor only, like `start`.
    func film(_ new: Setup) async throws {
        try await setup.video.change(to: new.video, on: stream)
        guard let separate = new.separate else { return }
        do { try await setup.separate?.change(to: separate, on: separateStream) } catch { queue.async { self.dropTracks() } }
    }

    /// Stops the streams and finishes the files. After a writing error (a full disk) what was written before it stays.
    /// False when there is nothing to play or `discard` is set, and then the folder is gone.
    func finish(discard: Bool = false) async -> Bool {
        async let videoStopped: Void? = try? stream?.stopCapture()
        async let screenStopped: Void? = try? separateStream?.stopCapture()
        _ = await (videoStopped, screenStopped)
        stream = nil
        separateStream = nil
        let (video, tracks, end) = await withCheckedContinuation { continuation in
            queue.async {
                let video: MovieFile? = if case .writing(let file) = self.phase { file } else { nil }
                let now = Self.now()
                // A screen that stopped long before the video would be a still picture in the editor.
                if let stopped = self.screenStopped, CMTimeSubtract(now, stopped).seconds > 1 { self.dropTracks() }
                let tracks = [self.screen, self.camera]
                // The camera is still running: from here on its pictures go nowhere.
                (self.screen, self.camera) = (nil, nil)
                self.phase = .finished
                self.latestVideo = nil
                self.latestScreen = nil
                continuation.resume(returning: (video, tracks, self.timeline.end(at: now)))
            }
        }
        guard !discard else {
            ([video] + tracks).forEach { $0?.discard() }
            folder.remove()
            return false
        }
        async let screenDone = tracks[0]?.finish(at: end) ?? false
        async let cameraDone = tracks[1]?.finish(at: end) ?? false
        async let videoDone = video?.finish(at: end) ?? false
        let done = await (video: videoDone, screen: screenDone, camera: cameraDone)
        if !done.camera { try? FileManager.default.removeItem(at: folder.camera) }
        if !done.screen { try? FileManager.default.removeItem(at: folder.screen) }
        if done.video { return true }
        if await folder.hasVideo() { return true }
        folder.remove()
        return false
    }

    // MARK: Pause

    func pause() {
        queue.async {
            guard case .writing = self.phase else { return }
            self.timeline.pause(at: Self.now())
        }
    }

    func resume() {
        queue.async {
            guard case .writing(let video) = self.phase, self.timeline.isPaused else { return }
            let now = Self.now()
            let seam = self.timeline.end(at: now)
            self.timeline.resume(at: now)
            if let latest = self.latestVideo { self.write { try video.append(latest, of: .screen, at: seam) } }
            if let latest = self.latestScreen { self.writeTracks { try self.screen?.append(latest, of: .screen, at: seam) } }
        }
    }

    /// Seconds into the video of what happens now, for the recording's events: 0 before the first picture,
    /// nil while paused and once the recording is over.
    func videoTime() -> Double? {
        let now = Self.now()
        return queue.sync {
            switch phase {
            case .awaitingFirstFrame: 0
            case .writing: timeline.videoSeconds(at: now)
            case .finished, .failed: nil
            }
        }
    }

    // MARK: Samples

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sampleBuffer.isValid else { return }
        if type == .screen {
            guard isCompleteFrame(sampleBuffer) else { return }
        } else {
            guard sampleBuffer.numSamples > 0 else { return }
        }
        if stream === separateStream { return separateFrame(sampleBuffer) }
        switch phase {
        case .awaitingFirstFrame:
            if type == .screen { begin(with: sampleBuffer) }
        case .writing(let video):
            if type == .screen { latestVideo = sampleBuffer }
            let duration = type == .screen ? CMTime.zero : sampleBuffer.duration
            guard let time = timeline.outputTime(for: sampleBuffer.presentationTimeStamp, duration: duration) else { return }
            write { try video.append(sampleBuffer, of: type, at: time) }
            if type != .screen { writeTracks { try screen?.append(sampleBuffer, of: type, at: time) } }
        case .finished, .failed:
            break
        }
    }

    /// The file written so far is still good: report it and leave the writer open, so `finish` keeps the take.
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        if stream === separateStream { return queue.async { self.screenStopped = Self.now() } }
        onFailure?(error)
    }

    /// Starts the files at the first picture. Audio captured before it is dropped.
    private func begin(with first: CMSampleBuffer) {
        let start = first.presentationTimeStamp
        write {
            let video = try MovieFile(folder.video, tracks: videoTracks, start: start)
            phase = .writing(video)
            timeline = PauseTimeline(start: start)
            latestVideo = first
            try video.append(first, of: .screen, at: start)
        }
        guard !screenTracks.isEmpty, case .writing = phase else { return }
        writeTracks {
            screen = try MovieFile(folder.screen, tracks: screenTracks, start: start)
            if let latestScreen { try screen?.append(latestScreen, of: .screen, at: start) }
        }
    }

    /// A picture of the screen alone. The first one in the file is moved to its start.
    private func separateFrame(_ sample: CMSampleBuffer) {
        let isFirst = latestScreen == nil
        latestScreen = sample
        guard let screen, let time = timeline.outputTime(for: sample.presentationTimeStamp, duration: .zero) else { return }
        writeTracks { try screen.append(sample, of: .screen, at: isFirst ? timeline.start : time) }
    }

    /// A picture of the camera, on `queue`, stamped with the host clock.
    func cameraFrame(_ sample: CMSampleBuffer) {
        guard screen != nil, let time = timeline.outputTime(for: sample.presentationTimeStamp, duration: .zero) else { return }
        writeTracks {
            if let camera { return try camera.append(sample, of: .screen, at: time) }
            guard let size = sample.formatDescription?.dimensions else { return }
            let file = try MovieFile(folder.camera, tracks: [MovieFile.video(width: Int(size.width) & ~1, height: Int(size.height) & ~1,
                                                                             fps: 30, quality: quality)], start: timeline.start)
            camera = file
            try file.append(sample, of: .screen, at: timeline.start)
        }
    }

    private func write(_ work: () throws -> Void) {
        do { try work() } catch { fail(error) }
    }

    private func writeTracks(_ work: () throws -> Void) {
        do { try work() } catch { dropTracks() }
    }

    /// The recording goes on as a video alone.
    private func dropTracks() {
        [screen, camera].forEach { $0?.discard() }
        (screen, camera, latestScreen, screenTracks) = (nil, nil, nil, [])
    }

    private func fail(_ error: Error) {
        switch phase {
        case .failed, .finished: return
        case .writing, .awaitingFirstFrame: phase = .failed
        }
        latestVideo = nil
        dropTracks()
        onFailure?(error)
    }

    /// ScreenCaptureKit stamps samples with `SCStream.synchronizationClock`, which is the host time clock.
    private static func now() -> CMTime {
        CMClockGetTime(CMClockGetHostTimeClock())
    }

    private func isCompleteFrame(_ sampleBuffer: CMSampleBuffer) -> Bool {
        guard CMSampleBufferGetImageBuffer(sampleBuffer) != nil,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: raw) else { return false }
        return status == .complete
    }
}

// MARK: - Sample buffer timing

extension CMSampleBuffer {
    /// A copy with every timestamp moved earlier by `delta`.
    func shifted(by delta: CMTime) -> CMSampleBuffer? {
        var count: CMItemCount = 0
        CMSampleBufferGetSampleTimingInfoArray(self, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count)
        guard count > 0 else { return nil }
        var infos = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: count)
        CMSampleBufferGetSampleTimingInfoArray(self, entryCount: count, arrayToFill: &infos, entriesNeededOut: &count)
        for index in infos.indices {
            infos[index].presentationTimeStamp = CMTimeSubtract(infos[index].presentationTimeStamp, delta)
            if infos[index].decodeTimeStamp.isValid {
                infos[index].decodeTimeStamp = CMTimeSubtract(infos[index].decodeTimeStamp, delta)
            }
        }
        var copy: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault, sampleBuffer: self,
                                                           sampleTimingEntryCount: count, sampleTimingArray: infos,
                                                           sampleBufferOut: &copy)
        return status == noErr ? copy : nil
    }
}
