//
//  RecordingStudioStyle.swift
//
//  Style settings and canvas layout for the recording studio. The layout
//  math is deterministic and shared verbatim between the live SwiftUI
//  preview and the offline exporter so what you see is what you export.
//

import CoreGraphics
import Foundation

/// The talking-head camera composited with the recording.
struct RecordingCameraBubbleSettings: Equatable {
    var isVisible = true
    /// Corner rounding of rectangular cameras as a fraction of their
    /// shorter side; 0.5 rounds them into a pill.
    var roundness: CGFloat = 0.25
    /// The arrangement outside any layout cue on the timeline.
    var layout = RecordingCameraLayout()
    /// A corner camera steps back a little while the screen is zoomed, so
    /// the eye goes where the action is.
    var shrinksDuringZoom = true
    /// How much smaller it gets once a zoom lands, as a fraction of its size.
    var zoomShrinkAmount: CGFloat = RecordingCameraBubbleSettings.defaultZoomShrinkAmount

    static let defaultZoomShrinkAmount: CGFloat = 0.1
    static let zoomShrinkAmountRange: ClosedRange<CGFloat> = 0.05...0.4
}

/// Everything the editor keeps of a recording's edits, written to `edit.json`.
struct RecordingEditDocument: Codable, Equatable {
    var style: StoredRecordingStudioStyle
    var zoomEnabled: Bool
    var zoomCues: [ZoomCue]
    /// Stretches shown in a layout other than the style's default.
    var cameraLayoutCues: [RecordingCameraLayoutCue]
    /// Text over the recording and pixelated regions of it, both on the
    /// source clock.
    var textOverlays: [RecordingTextOverlay]
    var redactions: [RecordingRedaction]
    /// Images and GIFs over the canvas (source clock) and audio clips
    /// under the video (edited clock); their files live in the recording's
    /// media folder.
    var imageOverlays: [RecordingImageOverlay]
    var audioClips: [RecordingAudioClip]
    /// Ordered source ranges that make up the edited movie.
    var clips: [RecordingClipSegment]
    var exportSettings: VideoCompressionSettings
    var showsClickEffects: Bool
    var showsKeystrokes: Bool
    var keystrokePlacement: RecordingKeystrokePlacement
    /// Single keys (game controls, typed letters) show alongside shortcuts.
    var showsSingleKeys: Bool
    /// The "2× ›››" badge over sped-up clips.
    var showsSpeedBadge: Bool
    var speedBadgePlacement: RecordingKeystrokePlacement
    var showsSubtitles: Bool
    var subtitleCues: [RecordingSubtitleCue]
    /// Word-level timing behind the cues.
    var subtitleWords: [RecordingTranscriptWord]
    var subtitleStyle: SubtitleBarStyle
    var exportAspect: ExportAspectPreset
    var exportAspectMode: ExportAspectContentMode
    /// Normalized top-left crop of the screen-video source.
    var videoCropRect: CGRect
    /// File name, inside the recording folder, of a soundtrack imported to
    /// stand in for the recording's own audio; nil when none was imported.
    var replacementAudioFileName: String?
    /// The imported file's original name, for the inspector.
    var replacementAudioDisplayName: String?
    /// How that soundtrack lines up with the recording, so it is cut with
    /// the picture.
    var replacementAudioSync: RecordingAudioSync?
    /// Flags dropped with M, on the source clock.
    var markers: [RecordingMarker]
    var audioExportFormat: RecordingAudioFormat
    var audioVolume: Double
    /// Typing and click sounds.
    var inputSounds: RecordingInputSoundSettings
}

struct StoredRecordingStudioStyle: Codable, Equatable {
    var background: StoredBackgroundStyle
    var padding: Double
    var cornerRadius: Double
    var border: StoredScreenshotBorder
    var shadow: Double
    var cursorScale: Double
    var hidesCursor: Bool
    var cursorStyle: RecordingCursorStyle
    var invertsCursor: Bool
    var cursorTilt: RecordingCursorTilt
    var hidesIdleCursor: Bool
    var hidesCursorWhileTyping: Bool
    var cameraIsVisible: Bool
    var cameraRoundness: Double
    var cameraLayout: RecordingCameraLayout
    var cameraShrinksDuringZoom: Bool
    var cameraZoomShrinkAmount: Double

    init(_ style: RecordingStudioStyle) {
        switch style.background {
        case .none:
            background = .none
        case .solid(let color):
            background = .solid(StoredColor(color))
        case .gradient(let gradient):
            background = .gradient(StoredGradient(gradient))
        case .customWallpaper(let wallpaper):
            background = .customWallpaper(path: wallpaper.url.path)
        }
        padding = Double(style.padding)
        cornerRadius = Double(style.cornerRadius)
        border = StoredScreenshotBorder(style.border)
        shadow = Double(style.shadow)
        cursorScale = Double(style.cursorScale)
        hidesCursor = style.hidesCursor
        cursorStyle = style.cursorStyle
        invertsCursor = style.invertsCursor
        cursorTilt = style.cursorTilt
        hidesIdleCursor = style.hidesIdleCursor
        hidesCursorWhileTyping = style.hidesCursorWhileTyping
        cameraIsVisible = style.camera.isVisible
        cameraRoundness = Double(style.camera.roundness)
        cameraLayout = style.camera.layout
        cameraShrinksDuringZoom = style.camera.shrinksDuringZoom
        cameraZoomShrinkAmount = Double(style.camera.zoomShrinkAmount)
    }

    var value: RecordingStudioStyle {
        let backgroundValue: AnnotationBackgroundStyle
        switch background {
        case .none:
            backgroundValue = .none
        case .solid(let color):
            backgroundValue = .solid(color.backgroundColor)
        case .gradient(let gradient):
            backgroundValue = .gradient(gradient.backgroundGradient)
        case .customWallpaper(let path):
            backgroundValue = .customWallpaper(AnnotationCustomWallpaper(url: URL(fileURLWithPath: path)))
        }

        return RecordingStudioStyle(
            background: backgroundValue,
            padding: CGFloat(padding),
            cornerRadius: CGFloat(cornerRadius),
            border: border.settings,
            shadow: CGFloat(shadow),
            cursorScale: CGFloat(cursorScale),
            hidesCursor: hidesCursor,
            cursorStyle: cursorStyle,
            invertsCursor: invertsCursor,
            cursorTilt: cursorTilt,
            hidesIdleCursor: hidesIdleCursor,
            hidesCursorWhileTyping: hidesCursorWhileTyping,
            camera: RecordingCameraBubbleSettings(
                isVisible: cameraIsVisible,
                roundness: CGFloat(cameraRoundness),
                layout: cameraLayout,
                shrinksDuringZoom: cameraShrinksDuringZoom,
                zoomShrinkAmount: min(
                    max(CGFloat(cameraZoomShrinkAmount), RecordingCameraBubbleSettings.zoomShrinkAmountRange.lowerBound),
                    RecordingCameraBubbleSettings.zoomShrinkAmountRange.upperBound
                )
            )
        )
    }
}

struct RecordingStudioStyle: Equatable {
    static let defaultCursorScale: CGFloat = 1.7

    static var defaultBackground: AnnotationBackgroundStyle {
        guard let gradient = AnnotationBackgroundGradient.presets.last else { return .none }
        return .gradient(gradient)
    }

    var background: AnnotationBackgroundStyle = RecordingStudioStyle.defaultBackground
    /// Card inset as a fraction of the canvas's smaller dimension.
    var padding: CGFloat = 0.06
    /// Card corner radius as a fraction of the canvas's smaller dimension.
    var cornerRadius: CGFloat = 0.02
    var border = AnnotationScreenshotBorderSettings(style: .glass)

    // A border sits in the existing padding. Reserve just enough space
    // for the ring at zero padding, including on Original's growing canvas.
    nonisolated var minimumFrameInset: CGFloat {
        guard border.isVisible else { return 0 }
        let thickness = min(border.thickness, 0.08)
        return thickness / (1 + 2 * thickness)
    }
    /// Shadow strength 0...1.
    var shadow: CGFloat = 0.45
    /// Synthetic cursor magnification (1 = natural size, up to 4).
    var cursorScale: CGFloat = RecordingStudioStyle.defaultCursorScale
    var hidesCursor = false
    var cursorStyle = RecordingCursorStyle.system
    /// Black vector pointers with a white outline.
    var invertsCursor = false
    var cursorTilt = RecordingCursorTilt.lean
    /// Fades the pointer out once it has rested for `idleCursorDelay`, and
    /// back in just before it moves or clicks again.
    var hidesIdleCursor = false
    static let idleCursorDelay: TimeInterval = 3
    /// Fades the pointer out as typing starts, until it moves or clicks.
    var hidesCursorWhileTyping = false

    /// The inactivity a pointer timeline hides the pointer after, if any.
    var idleCursorHideDelay: TimeInterval? {
        hidesIdleCursor ? Self.idleCursorDelay : nil
    }
    var camera = RecordingCameraBubbleSettings()
}

/// Cross-video defaults for Studio choices that should follow the user from
/// one recording to the next: the last look and toggles set in any recording
/// are where the next new recording starts. A recording's own
/// `edit.json` wins whenever it has already been edited.
enum RecordingStudioDefaults {
    private static let styleKey = "recordingStudio.lastUsedStyle.v1"
    private static let zoomEnabledKey = "recordingStudio.lastUsedZoomEnabled.v1"
    private static let showsClickEffectsKey = "recordingStudio.lastUsedShowsClickEffects.v1"

    /// The look a new recording opens with. The camera always starts shown;
    /// whether a recording has one is up to the recording.
    static var style: RecordingStudioStyle {
        get {
            var style: RecordingStudioStyle
            if let data = StudioHost.defaults.data(forKey: styleKey),
               let stored = try? JSONDecoder().decode(StoredRecordingStudioStyle.self, from: data) {
                style = stored.value
            } else {
                style = RecordingStudioStyle()
            }
            if style.hasMissingCustomWallpaper {
                style.background = RecordingStudioStyle.defaultBackground
            }
            style.camera.isVisible = true
            return style
        }
        set {
            guard let data = try? JSONEncoder().encode(StoredRecordingStudioStyle(newValue)) else { return }
            StudioHost.defaults.set(data, forKey: styleKey)
        }
    }

    static var zoomEnabled: Bool {
        get { StudioHost.defaults.object(forKey: zoomEnabledKey) as? Bool ?? true }
        set { StudioHost.defaults.set(newValue, forKey: zoomEnabledKey) }
    }

    /// Nil until click effects are first toggled in Studio.
    static var showsClickEffects: Bool? {
        get { StudioHost.defaults.object(forKey: showsClickEffectsKey) as? Bool }
        set { StudioHost.defaults.set(newValue, forKey: showsClickEffectsKey) }
    }
}

/// Deterministic canvas layout shared by the preview and the exporter.
/// All rects are in the given canvas space with a top-left origin. `make`
/// produces the resting card; a camera layout frame then moves the card and
/// places the camera (RecordingCameraLayoutResolver).
nonisolated struct RecordingStudioLayout: Sendable, Equatable {
    /// Original follows the visible source, then adds an equal border without
    /// stretching the video. Padding remains a fraction of the canvas's short side.
    static func originalCanvasSize(
        sourceSize: CGSize,
        style: RecordingStudioStyle,
        contentCropRect: CGRect
    ) -> CGSize {
        let crop = RecordingVideoCropGeometry.isCropped(contentCropRect)
            ? RecordingVideoCropGeometry.normalized(contentCropRect)
            : RecordingVideoCropGeometry.unit
        let visibleSize = CGSize(
            width: sourceSize.width * crop.width,
            height: sourceSize.height * crop.height
        )
        let padding = min(max(style.padding, style.minimumFrameInset), 0.475)
        let inset = min(visibleSize.width, visibleSize.height) * padding / (1 - 2 * padding)
        return CGSize(width: visibleSize.width + 2 * inset, height: visibleSize.height + 2 * inset)
    }

    let canvasSize: CGSize
    let cardRect: CGRect
    let cardCornerRadius: CGFloat
    let bubbleRect: CGRect
    let bubbleCornerRadius: CGFloat
    /// The video's base draw size at magnification 1. Equal to the card
    /// when the content shares its aspect (the normal case); when a
    /// reframe export renders into a different aspect, this is the
    /// aspect-fill size so the content covers the card without stretching.
    let contentFillSize: CGSize
    /// Source region the layout frames, before any animated zoom.
    var contentCropRect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// Set by a camera layout frame; the resting layout shows the screen
    /// and no camera until a frame is applied.
    var screenOpacity: CGFloat = 1
    var cameraOpacity: CGFloat = 1
    /// How far the camera is cut out of its background; see
    /// RecordingCameraLayoutFrame.cameraCutout.
    var cameraCutout: CGFloat = 0
    /// See RecordingCameraLayoutFrame.cameraFloats.
    var cameraFloats: CGFloat = 1

    /// How the framed camera is lifted off what's under it, as fractions of
    /// the canvas's short side (alphas before the camera's own opacity).
    /// A floating bubble keeps a fixed shadow and hairline so it reads over
    /// the screen; a pane matches the screen card: the style's shadow and
    /// no border.
    struct CameraFrameStyle: Sendable, Equatable {
        var shadowOffset: CGFloat
        var shadowBlur: CGFloat
        var shadowAlpha: CGFloat
        var borderAlpha: CGFloat
    }

    nonisolated func cameraFrameStyle(for style: RecordingStudioStyle) -> CameraFrameStyle {
        let floats = min(max(cameraFloats, 0), 1)
        let paneStrength = style.background == .none || style.shadow <= 0.01 ? 0 : style.shadow
        let paneBlur = 0.045 * paneStrength
        func mix(_ pane: CGFloat, _ floating: CGFloat) -> CGFloat { pane + (floating - pane) * floats }
        return CameraFrameStyle(
            shadowOffset: mix(paneBlur * 0.35, 0.009),
            shadowBlur: mix(paneBlur, 0.022),
            shadowAlpha: mix(0.55 * paneStrength, 0.35),
            borderAlpha: 0.25 * floats
        )
    }

    /// How content occupies a card whose aspect differs from the video's.
    enum ContentMode: Sendable {
        /// Aspect-fill: content covers the card and gets cropped.
        case fill
        /// Aspect-fit: the card itself shrinks to the content's aspect so
        /// the whole recording stays visible.
        case fit
    }

    /// Gap kept between a corner camera and the edge of the card.
    static func bubbleMargin(forMinDimension minDimension: CGFloat) -> CGFloat {
        (minDimension * 0.03).rounded()
    }

    static func make(
        canvasSize: CGSize,
        style: RecordingStudioStyle,
        usesUniformPadding: Bool = false,
        contentAspect: CGFloat? = nil,
        contentMode: ContentMode = .fill,
        contentCropRect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)
    ) -> RecordingStudioLayout {
        let minDimension = min(canvasSize.width, canvasSize.height)
        let minimumInset = style.minimumFrameInset * minDimension
        let inset = usesUniformPadding
            ? max(minimumInset, min(max(style.padding, 0), 0.475) * minDimension)
            : max(ceil(minimumInset), (style.padding * minDimension).rounded())
        // Fixed presets retain their existing scale-based layout. Original's
        // canvas already includes the border, so inset each edge equally.
        let cardScale = max(0.05, 1 - 2 * inset / minDimension)
        var cardSize = usesUniformPadding ? CGSize(
            width: canvasSize.width - 2 * inset,
            height: canvasSize.height - 2 * inset
        ) : CGSize(
            width: (canvasSize.width * cardScale).rounded(),
            height: (canvasSize.height * cardScale).rounded()
        )
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        let normalizedCrop = contentCropRect.standardized.intersection(unit)
        let crop = normalizedCrop.width > 0.0001 && normalizedCrop.height > 0.0001
            ? normalizedCrop
            : unit
        let hasContentCrop = crop.minX > 0.0005
            || crop.minY > 0.0005
            || crop.width < 0.999
            || crop.height < 0.999
        let sourceAspect = contentAspect ?? (canvasSize.height > 0 ? canvasSize.width / canvasSize.height : 1)
        let cardAspect: CGFloat? = if hasContentCrop {
            sourceAspect * crop.width / crop.height
        } else if case .fit = contentMode {
            contentAspect
        } else {
            nil
        }
        if let cardAspect, cardAspect > 0, !usesUniformPadding {
            // Fixed presets keep their canvas; Original already follows the crop.
            let fitHeight = min(cardSize.height, cardSize.width / cardAspect)
            cardSize = CGSize(
                width: (cardAspect * fitHeight).rounded(),
                height: fitHeight.rounded()
            )
        }
        let cardRect = CGRect(
            x: usesUniformPadding ? (canvasSize.width - cardSize.width) / 2
                : ((canvasSize.width - cardSize.width) / 2).rounded(),
            y: usesUniformPadding ? (canvasSize.height - cardSize.height) / 2
                : ((canvasSize.height - cardSize.height) / 2).rounded(),
            width: cardSize.width,
            height: cardSize.height
        )
        let cardCornerRadius = style.cornerRadius * minDimension

        var contentFillSize = cardRect.size
        if hasContentCrop {
            // Draw the full source behind the card at the scale where the
            // selected source rectangle fills it exactly. The viewport anchor
            // then positions that rectangle without touching other layers.
            // Pixel rounding can slightly change the card's aspect. Use one
            // uniform source scale for every output mode, including Fit.
            let fillHeight = max(
                cardRect.height / crop.height,
                cardRect.width / (crop.width * sourceAspect)
            )
            contentFillSize = CGSize(width: sourceAspect * fillHeight, height: fillHeight)
        } else if let contentAspect, contentAspect > 0, cardRect.height > 0 {
            let fillHeight = max(cardRect.height, cardRect.width / contentAspect)
            contentFillSize = CGSize(
                width: contentAspect * fillHeight,
                height: fillHeight
            )
        }

        return RecordingStudioLayout(
            canvasSize: canvasSize,
            cardRect: cardRect,
            cardCornerRadius: cardCornerRadius,
            bubbleRect: .zero,
            bubbleCornerRadius: 0,
            contentFillSize: contentFillSize,
            contentCropRect: crop,
            cameraOpacity: 0
        )
    }

    /// Where the (zoomed) screen video draws, given a viewport frame. The
    /// video fills the card at magnification 1 (aspect-filling when the
    /// content and card aspects differ); zooming grows the draw rect while
    /// keeping the viewport anchor point pinned to the card center.
    func frameRect(for viewport: ViewportFrame) -> CGRect {
        let drawWidth = contentFillSize.width * viewport.magnification
        let drawHeight = contentFillSize.height * viewport.magnification
        return CGRect(
            x: cardRect.midX - viewport.anchor.x * drawWidth,
            y: cardRect.midY - viewport.anchor.y * drawHeight,
            width: drawWidth,
            height: drawHeight
        )
    }
}

/// Maps the existing zoom camera into a manually selected source crop. The
/// card's base draw size already makes the crop fill at magnification 1; this
/// only supplies the crop center and keeps later zoom anchors inside it.
nonisolated enum RecordingVideoCropGeometry {
    static let unit = CGRect(x: 0, y: 0, width: 1, height: 1)

    static func normalized(_ requested: CGRect) -> CGRect {
        let crop = requested.standardized.intersection(unit)
        guard crop.width > 0.0001, crop.height > 0.0001 else { return unit }
        return crop
    }

    static func isCropped(_ requested: CGRect) -> Bool {
        let crop = normalized(requested)
        return crop.minX > 0.0005
            || crop.minY > 0.0005
            || crop.width < 0.999
            || crop.height < 0.999
    }

    static func viewport(_ base: ViewportFrame, crop requested: CGRect) -> ViewportFrame {
        let crop = normalized(requested)
        guard isCropped(crop) else { return base }

        let magnification = max(base.magnification, 1)
        let center = CGPoint(x: crop.midX, y: crop.midY)
        let halfWidth = crop.width / CGFloat(2 * magnification)
        let halfHeight = crop.height / CGFloat(2 * magnification)
        let target = CGPoint(
            x: min(max(base.anchor.x, crop.minX + halfWidth), crop.maxX - halfWidth),
            y: min(max(base.anchor.y, crop.minY + halfHeight), crop.maxY - halfHeight)
        )
        // At 1x the manual crop owns the camera center. Blend quickly into
        // the existing smoothed zoom anchor as the zoom begins.
        let progress = CGFloat(min(max((magnification - 1) / 0.12, 0), 1))
        return ViewportFrame(
            magnification: magnification,
            anchor: CGPoint(
                x: center.x + (target.x - center.x) * progress,
                y: center.y + (target.y - center.y) * progress
            )
        )
    }
}
