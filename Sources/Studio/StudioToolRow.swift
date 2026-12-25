//
//  StudioToolRow.swift
//  Screendrop
//
//  The one row of Liquid Glass between the picture and the timeline. Play
//  and the time on the left; the tools in the middle, with the controls of
//  whichever is in hand in a second capsule beside them; editing on the
//  right. It takes the place of a sidebar: only one tool's controls show at
//  a time, and the ones that don't fit open in a panel over the stage.
//
//  Glass is one layer here. The capsules float on the window's flat ground,
//  and the fields inside one are plain fills. The one exception is the bead
//  of clear, tinted glass that marks the tool in hand. All of it shares a
//  `GlassEffectContainer`, so the
//  options capsule melts from one tool's width into the next.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Transport

// MARK: - Options

// MARK: - Pieces

extension RecordingStudioModel {
    /// Turns typing and click sounds on or off together, for whichever the
    /// recording has.
    func toggleInputSounds() {
        var settings = inputSounds
        let isOn = !settings.isEnabled
        settings.typing = isOn && hasTypingForSounds
        settings.clicks = isOn && hasClicksForSounds
        inputSounds = settings
    }

    func pickBackgroundWallpaper(into store: AnnotationWallpaperStore) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.title = "Choose Video Background Wallpaper"
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            store.addRecentWallpaper(url)
            self?.style.background = .customWallpaper(AnnotationCustomWallpaper(url: url))
        }
    }
}
