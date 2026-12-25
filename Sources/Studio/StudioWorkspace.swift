//
//  StudioWorkspace.swift
//  Screendrop
//
//  What the Studio window itself remembers, apart from the recording: which
//  tool is in hand, whether its full settings are open, and the ground the
//  window stands on, tinted from the video's own background.
//

import AppKit
import ImageIO
import SwiftUI

/// The tools in the glass row under the picture. Each is one thing you can
/// change about the whole video; its controls sit beside it.
enum StudioTool: String, CaseIterable, Identifiable, GlassTool {
    case backdrop, frame, camera, zoom, cursor, captions, sound

    var id: String { rawValue }

    var title: String {
        switch self {
        case .backdrop: "Backdrop"
        case .frame: "Frame"
        case .camera: "Camera"
        case .zoom: "Zoom"
        case .cursor: "Cursor"
        case .captions: "Captions"
        case .sound: "Sound"
        }
    }

    var systemImage: String {
        switch self {
        case .backdrop: "paintpalette"
        case .frame: "macwindow"
        case .camera: "person.crop.square"
        case .zoom: "plus.magnifyingglass"
        case .cursor: "pointer.arrow"
        case .captions: "captions.bubble"
        case .sound: "speaker.wave.2"
        }
    }

    /// The row sets the tools in three groups: how it looks, how it moves,
    /// and what is heard and read.
    var startsGroup: Bool { self == .zoom || self == .captions }

    /// The tools that have something to act on in this recording.
    @MainActor
    static func available(for model: RecordingStudioModel) -> [StudioTool] {
        allCases.filter { tool in
            switch tool {
            case .backdrop, .frame, .zoom, .sound: true
            case .camera: model.hasCameraVideo
            case .cursor: model.pointerIsSynthesized || model.hasKeystrokes
            case .captions: model.canTranscribe || model.hasSubtitles
            }
        }
    }
}

/// What the row's controls and the settings panel are about: something
/// picked on the timeline or the picture, or else the tool in hand.
enum StudioFocus: Hashable {
    case tool(StudioTool)
    case zoom(UUID)
    case layout(UUID)
    case audio(UUID)
    case text(UUID)
    case redaction(UUID)
    case image(UUID)
    case clip(UUID)

    /// The tool lit in the row; none while the focus is something laid over
    /// the video, which no tool stands for.
    var tool: StudioTool? {
        switch self {
        case .tool(let tool): tool
        case .zoom: .zoom
        case .layout: .camera
        case .audio: .sound
        case .text, .redaction, .image, .clip: nil
        }
    }

    /// Items whose settings don't fit the row open the panel by themselves.
    var opensPanel: Bool {
        switch self {
        case .tool, .zoom, .audio, .clip: false
        case .layout, .text, .redaction, .image: true
        }
    }
}

extension RecordingStudioModel {
    /// The item picked on the timeline or the picture.
    var focusedItem: StudioFocus? {
        if let cue = selectedCue { return .zoom(cue.id) }
        if let cue = selectedLayoutCue { return .layout(cue.id) }
        if let text = selectedText { return .text(text.id) }
        if let redaction = selectedRedaction { return .redaction(redaction.id) }
        if let image = selectedImage { return .image(image.id) }
        if let clip = selectedAudioClip { return .audio(clip.id) }
        if let clip = selectedClip { return .clip(clip.id) }
        return nil
    }
}

// MARK: - Ground
