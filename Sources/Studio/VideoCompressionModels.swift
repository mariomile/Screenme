import Foundation

enum VideoCompressionQuality: String, CaseIterable, Identifiable, Codable, Sendable {
    case high = "High"
    case medium = "Medium"
    case low = "Low"

    var id: String { rawValue }
}

enum VideoCompressionCodec: String, CaseIterable, Identifiable, Codable, Sendable {
    case h264 = "H.264"
    case hevc = "HEVC"

    var id: String { rawValue }
}

enum VideoCompressionResolution: String, CaseIterable, Identifiable, Codable, Sendable {
    case original = "Original"
    case p1080 = "1080p"
    case p720 = "720p"
    case p480 = "480p"

    var id: String { rawValue }
}

/// What an export is delivered as. The two videos hold the same encoded
/// picture and sound, only the wrapper differs; a GIF is made from a render.
nonisolated enum VideoExportContainer: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Native QuickTime, for Apple apps.
    case mov = "MOV"
    /// Plays outside Apple platforms: Slack, Discord, browsers, Windows.
    case mp4 = "MP4"
    case gif = "GIF"

    var id: String { rawValue }

}

nonisolated enum VideoExportFrameRate: String, CaseIterable, Identifiable, Codable, Sendable {
    case fps30 = "30 fps"
    case fps60 = "60 fps"

    var id: String { rawValue }
    var framesPerSecond: Double { self == .fps30 ? 30 : 60 }
}

nonisolated struct VideoCompressionSettings: Codable, Equatable, Sendable {
    static let gifFrameRates = [10, 15, 20, 30]
    /// 0 keeps the video's width.
    static let gifWidths = [0, 1920, 1280, 960, 640]

    var quality: VideoCompressionQuality = .medium
    /// HEVC: the hardware encoder runs it ~1.7x faster than H.264 at Retina
    /// sizes, and exports are bound by the encoder.
    var codec: VideoCompressionCodec = .hevc
    var resolution: VideoCompressionResolution = .original
    var removeAudio = false
    var container: VideoExportContainer = .mp4
    var frameRate: VideoExportFrameRate = .fps60
    var motionBlurEnabled = true
    var gifFPS = 15
    var gifMaxWidth = 1280
}
