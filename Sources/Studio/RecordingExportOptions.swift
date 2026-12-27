//
//  RecordingExportOptions.swift
//
//  Export settings are asked for at the moment of export rather than parked
//  in a collapsed inspector section nobody opens: a button opens a small
//  options popover, and confirming remembers the choice as the default for
//  the next recording.
//

import SwiftUI

/// Remembers the last-confirmed export settings, so a recording that was
/// never exported starts from them.
enum RecordingExportPreferences {
    private static let settingsKey = "recordingExportDefaultSettings"

    static var lastSettings: VideoCompressionSettings {
        get {
            guard let data = StudioHost.defaults.data(forKey: settingsKey),
                  let decoded = try? JSONDecoder().decode(VideoCompressionSettings.self, from: data) else {
                return VideoCompressionSettings()
            }
            return decoded
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            StudioHost.defaults.set(data, forKey: settingsKey)
        }
    }
}

/// The options form shown from the Export button. Format comes first: a GIF
/// has only a width and a frame rate. Confirming hands back the settings and
/// remembers them.
struct RecordingExportOptionsPopover: View {
    let onConfirm: (VideoCompressionSettings) -> Void

    @State private var settings: VideoCompressionSettings
    @Environment(\.dismiss) private var dismiss

    init(
        initialSettings: VideoCompressionSettings,
        onConfirm: @escaping (VideoCompressionSettings) -> Void
    ) {
        self.onConfirm = onConfirm
        _settings = State(initialValue: initialSettings)
    }

    var body: some View {
        InspectorPopover(
            title: "Export Options",
            confirmTitle: "Export",
            onCancel: { dismiss() },
            onConfirm: {
                let confirmed = settings
                RecordingExportPreferences.lastSettings = confirmed
                dismiss()
                onConfirm(confirmed)
            }
        ) {
            VStack(alignment: .leading, spacing: InspectorMetrics.rowSpacing) {
                segmented("Format", options: VideoExportContainer.allCases, selection: $settings.container)
                InspectorHint(formatHint)

                if settings.container == .gif {
                    choice(
                        "Width",
                        options: VideoCompressionSettings.gifWidths,
                        selection: $settings.gifMaxWidth,
                        title: { $0 == 0 ? "Original" : "\($0)" }
                    )
                    choice(
                        "Frame rate",
                        options: VideoCompressionSettings.gifFrameRates,
                        selection: $settings.gifFPS,
                        title: { "\($0) fps" }
                    )
                } else {
                    segmented("Quality", options: VideoCompressionQuality.allCases, selection: $settings.quality)
                    segmented("Codec", options: VideoCompressionCodec.allCases, selection: $settings.codec)
                    segmented("Resolution", options: VideoCompressionResolution.allCases, selection: $settings.resolution)
                    segmented("Frame rate", options: VideoExportFrameRate.allCases, selection: $settings.frameRate)

                    toggle("Motion blur", isOn: $settings.motionBlurEnabled)
                        .help("Soften motion during zooms and pans. Turn off for faster exports with sharper motion.")

                    toggle("Include audio", isOn: Binding(
                        get: { !settings.removeAudio },
                        set: { settings.removeAudio = !$0 }
                    ))
                    .padding(.top, 2)
                }
            }
        }
    }

    private var formatHint: String {
        switch settings.container {
        case .mov:
            "Native QuickTime format for Apple apps."
        case .mp4:
            "Plays on more platforms, including Windows, browsers, and Slack."
        case .gif:
            "A silent loop that plays anywhere, for chat and docs."
        }
    }

    private func toggle(_ title: String, isOn: Binding<Bool>) -> some View {
        InspectorToggleRow(title, isOn: isOn)
    }

    /// Segmented row matching the inspector's group-label-above-control
    /// rhythm, so the popover reads as the same control system as the panel.
    private func segmented<Option: Hashable & RawRepresentable>(
        _ title: String,
        options: [Option],
        selection: Binding<Option>
    ) -> some View where Option.RawValue == String {
        VStack(alignment: .leading, spacing: InspectorMetrics.groupLabelSpacing) {
            InspectorGroupLabel(title)
            InspectorSegmented(
                options: options,
                isSelected: { $0 == selection.wrappedValue },
                onTap: { selection.wrappedValue = $0 },
                label: {
                    Text($0.rawValue)
                        .font(.inspectorSegment)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            )
        }
    }

    private func choice<Value: Hashable>(
        _ label: String,
        options: [Value],
        selection: Binding<Value>,
        title: @escaping (Value) -> String
    ) -> some View {
        VStack(alignment: .leading, spacing: InspectorMetrics.groupLabelSpacing) {
            InspectorGroupLabel(label)
            InspectorSegmented(
                options: options,
                isSelected: { $0 == selection.wrappedValue },
                onTap: { selection.wrappedValue = $0 },
                label: {
                    Text(title($0))
                        .font(.inspectorSegment)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            )
        }
    }
}
