import AppKit
import CoreMedia
import ScreenCaptureKit

/// Everything ScreenCaptureKit needs for one recording, plus the pixel size and frame rate of the output.
struct CaptureSetup {
    private(set) var filter: SCContentFilter
    private(set) var configuration: SCStreamConfiguration
    let width: Int
    let height: Int
    let fps: Int

    /// Builds the filter and configuration for `target` with `CaptureTarget.streamSetup`.
    /// `overlays` (click highlights, keystrokes, webcam) are Screenme windows filmed on purpose.
    /// `editorFPS`: the screen alone for the video editor, at that frame rate, without the cursor; the sound comes with the video.
    @MainActor
    static func make(for target: CaptureTarget, settings: RecordingSettings, overlays: [NSWindow],
                     editorFPS: Int? = nil) async throws -> CaptureSetup {
        let profile = settings.profile
        let (filter, config) = try await target.streamSetup(showsCursor: settings.filmsCursor && editorFPS == nil, retina: profile.retina,
                                                            including: overlays.map { CGWindowID($0.windowNumber) },
                                                            hidingNotifications: settings.hideNotifications)
        var width = CGFloat(config.width)
        var height = CGFloat(config.height)
        let longest = max(width, height)
        if longest > 4096 {
            width *= 4096 / longest
            height *= 4096 / longest
        }
        // H.264 wants even dimensions.
        let pixelWidth = max(2, Int(width) & ~1)
        let pixelHeight = max(2, Int(height) & ~1)
        config.width = pixelWidth
        config.height = pixelHeight

        let fps = editorFPS ?? profile.fps
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
        config.queueDepth = 8
        config.colorSpaceName = CGColorSpace.sRGB

        if settings.systemAudio && profile.capturesAudio && editorFPS == nil {
            config.capturesAudio = true
            config.excludesCurrentProcessAudio = true
            config.sampleRate = 48000
            config.channelCount = 2
        }
        if settings.microphone && profile.capturesAudio && editorFPS == nil && Permission.microphone.isGranted {
            config.captureMicrophone = true
            if !settings.microphoneID.isEmpty { config.microphoneCaptureDeviceID = settings.microphoneID }
        }
        return CaptureSetup(filter: filter, configuration: config, width: pixelWidth, height: pixelHeight, fps: fps)
    }

    /// The frame rate at which the screen can be filmed a second time beside this one, for the video editor. The encoder is
    /// shared: past what it keeps up with (measured on an M4 Pro) the second one runs at 30, and beside a 4K video at 60
    /// there is no room for it, so this one keeps all its frames.
    var editorFPS: Int? {
        switch width * height * fps {
        case ...300_000_000: fps
        case ...450_000_000: min(fps, 30)
        default: nil
        }
    }

    /// Films what `new` says on the running `stream`, at the size it started with.
    mutating func change(to new: CaptureSetup, on stream: SCStream?) async throws {
        new.configuration.width = width
        new.configuration.height = height
        try await stream?.updateConfiguration(new.configuration)
        try await stream?.updateContentFilter(new.filter)
        (filter, configuration) = (new.filter, new.configuration)
    }
}
