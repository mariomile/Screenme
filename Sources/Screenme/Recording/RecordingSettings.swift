import Foundation

extension Pref {
    static let recordingFormat = PrefKey(name: "recordingFormat", defaultValue: RecordingFormat.video)
    static let recordingWebcamSize = PrefKey(name: "recordingWebcamSize", defaultValue: WebcamSize.medium)
    static let recordingWebcamID = PrefKey(name: "recordingWebcamID", defaultValue: "") // "" = default camera
}

enum RecordingFormat: String {
    case video, gif
}

/// Everything that shapes one recording. The pre-record bar edits a copy and hands it to the recording when
/// the user presses Record; frame rate and quality come from Settings.
struct RecordingSettings {
    var format: RecordingFormat
    var fps: Int
    var quality: VideoQuality
    var showCursor: Bool
    /// Settings > Recording > Smooth cursor: the video is filmed without the cursor and the editor draws it.
    var smoothCursor: Bool
    var highlightClicks: Bool
    var showKeystrokes: Bool
    var microphone: Bool
    var microphoneID: String
    var systemAudio: Bool
    var webcam: Bool
    var webcamSize: WebcamSize
    var webcamID: String
    var countdown: Int
    var hideDesktopIcons: Bool
    /// Leaves notification banners out of the video; they still show on screen.
    var hideNotifications: Bool

    /// The settings as last saved.
    static var saved: RecordingSettings {
        RecordingSettings(
            format: Prefs[Pref.recordingFormat],
            fps: Prefs[Pref.recordingFPS] >= 60 ? 60 : 30,
            quality: Prefs[Pref.recordingQuality],
            showCursor: Prefs[Pref.recordingShowCursor],
            smoothCursor: Prefs[Pref.recordingSmoothCursor],
            highlightClicks: Prefs[Pref.recordingHighlightClicks],
            showKeystrokes: Prefs[Pref.recordingShowKeystrokes],
            microphone: Prefs[Pref.recordingMicrophone],
            microphoneID: Prefs[Pref.recordingMicrophoneID],
            systemAudio: Prefs[Pref.recordingSystemAudio],
            webcam: Prefs[Pref.recordingWebcam],
            webcamSize: Prefs[Pref.recordingWebcamSize],
            webcamID: Prefs[Pref.recordingWebcamID],
            countdown: max(0, Prefs[Pref.recordingCountdown]),
            hideDesktopIcons: Prefs[Pref.recordingHideDesktopIcons],
            hideNotifications: Prefs[Pref.recordingHideNotifications])
    }

    /// These settings for a recording an agent will read: the same picture, always a video with the microphone, and
    /// nothing that delays the start or the report.
    var forAgent: RecordingSettings {
        var settings = self
        settings.format = .video
        settings.microphone = true
        settings.systemAudio = false
        settings.webcam = false
        settings.countdown = 0
        settings.smoothCursor = false
        settings.showCursor = true
        settings.hideDesktopIcons = false
        return settings
    }

    /// Saves what the pre-record bar edits. Frame rate and quality belong to Settings and are left alone.
    func save() {
        Prefs[Pref.recordingFormat] = format
        Prefs[Pref.recordingShowCursor] = showCursor
        Prefs[Pref.recordingHighlightClicks] = highlightClicks
        Prefs[Pref.recordingShowKeystrokes] = showKeystrokes
        Prefs[Pref.recordingMicrophone] = microphone
        Prefs[Pref.recordingMicrophoneID] = microphoneID
        Prefs[Pref.recordingSystemAudio] = systemAudio
        Prefs[Pref.recordingWebcam] = webcam
        Prefs[Pref.recordingWebcamSize] = webcamSize
        Prefs[Pref.recordingWebcamID] = webcamID
        Prefs[Pref.recordingCountdown] = countdown
        Prefs[Pref.recordingHideDesktopIcons] = hideDesktopIcons
        Prefs[Pref.recordingHideNotifications] = hideNotifications
    }

    /// The cursor is left out of the video and drawn later by the video editor. GIF recordings have no editor,
    /// so they keep the filmed cursor.
    var rendersCursorLater: Bool { showCursor && smoothCursor && format == .video }

    /// Whether ScreenCaptureKit films the cursor.
    var filmsCursor: Bool { showCursor && !rendersCursorLater }

    /// How the stream is filmed for the chosen format. GIFs are filmed at 1x, at most 30 fps and without sound:
    /// they end up small and silent anyway.
    var profile: CaptureProfile {
        switch format {
        case .video: CaptureProfile(retina: true, fps: fps, capturesAudio: true)
        case .gif: CaptureProfile(retina: false, fps: min(fps, 30), capturesAudio: false)
        }
    }
}

struct CaptureProfile {
    let retina: Bool
    let fps: Int
    let capturesAudio: Bool
}
