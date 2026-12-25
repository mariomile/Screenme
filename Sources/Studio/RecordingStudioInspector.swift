//
//  RecordingStudioInspector.swift
//  Screendrop
//
//  Every setting of one tool, or of the one thing picked on the timeline or
//  the picture, in a glass panel floating over the stage. The tool row holds
//  the controls used most; this opens from it for the rest, and by itself
//  for things whose settings don't fit a row, such as text. It is only as
//  tall as what it holds.
//

import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

extension RecordingStudioExportState {
    /// The state's kind without its payload, so progress ticks don't count
    /// as a change of state.
    var phase: Int {
        switch self {
        case .idle: 0
        case .exporting: 1
        case .finished: 2
        case .failed: 3
        }
    }
}


// MARK: - Audio export options

/// Asks for the soundtrack format at export time.
struct StudioAudioExportOptions: View {
    @Binding var format: RecordingAudioFormat
    @Binding var includesAddedAudio: Bool
    let onExport: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        InspectorPopover(
            title: "Export Audio",
            confirmTitle: "Export",
            width: 260,
            onCancel: { dismiss() },
            onConfirm: onExport
        ) {
            VStack(alignment: .leading, spacing: InspectorMetrics.rowSpacing) {
                InspectorSegmented(
                    options: RecordingAudioFormat.allCases,
                    isSelected: { $0 == format },
                    onTap: { format = $0 },
                    label: { Text($0.title).font(.inspectorSegment) }
                )

                InspectorHint(
                    format == .m4a
                        ? "Compact AAC audio, accepted by most enhancement tools."
                        : "Uncompressed, for tools that accept nothing else."
                )

                InspectorToggleRow("Include added audio", isOn: $includesAddedAudio)
                InspectorHint(
                    includesAddedAudio
                        ? "Music and sound on the audio lanes are mixed in."
                        : "Just the video's own sound, ready to clean up and bring back with Replace."
                )
            }
        }
    }
}

/// Studio's pointer styles in the shared pointer picker.
struct StudioCursorStylePicker: View {
    @Binding var selection: RecordingCursorStyle
    /// Shows the vector arrows black inside a white outline.
    let inverted: Bool

    var body: some View {
        PointerStylePicker(
            options: RecordingCursorStyle.allCases,
            selection: $selection,
            title: \.title,
            variant: inverted,
            artwork: { style in
                style.shape?.artwork(inverted: inverted) ?? PointerArtworkCapture.defaultArtwork()
            }
        )
    }
}

extension RecordingKeystrokePlacement {
    var positionTitle: String {
        "\(isTop ? "Top" : "Bottom") \(title.lowercased())"
    }
}

/// Where a caption-like badge sits: a row like every other, its value a
/// small 3×2 grid of the spots along the video's top and bottom edges,
/// the chosen one filled.
struct StudioPlacementPicker: View {
    @Binding var selection: RecordingKeystrokePlacement

    @State private var hovered: RecordingKeystrokePlacement?

    private static let rows: [[RecordingKeystrokePlacement]] = [
        [.topLeft, .topCenter, .topRight],
        [.bottomLeft, .bottomCenter, .bottomRight],
    ]
    /// Between the row's edge and the grid's well.
    private static let inset: CGFloat = 4
    /// Between the well's edge and its spots.
    private static let wellPadding: CGFloat = 2
    /// Each spot's click target; the drawn bar sits inside it.
    private static let cell = CGSize(width: 20, height: 10)

    var body: some View {
        HStack(spacing: 8) {
            Text("Position")
                .font(.inspectorLabel)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            grid
        }
        // Lines up with the labels of the switch and slider rows.
        .padding(.leading, 8)
        .padding(.trailing, Self.inset)
        .frame(height: InspectorMetrics.sliderHeight)
        .inspectorField()
    }

    private var grid: some View {
        // Concentric with the row: its radius less the inset.
        let well = RoundedRectangle(
            cornerRadius: InspectorMetrics.fieldRadius - Self.inset,
            style: .continuous
        )
        return VStack(spacing: 0) {
            ForEach(Self.rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(row) { spot($0) }
                }
            }
        }
        .padding(Self.wellPadding)
        .background(well.fill(InspectorControlPalette.cardFill))
    }

    private func spot(_ placement: RecordingKeystrokePlacement) -> some View {
        let isSelected = placement == selection
        let opacity = isSelected ? 0.85 : hovered == placement ? 0.32 : 0.14
        return Button {
            selection = placement
        } label: {
            // Nested in the well: its radius less the padding and the gap
            // around the bar.
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Color.primary.opacity(opacity))
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
                .frame(width: Self.cell.width, height: Self.cell.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovering in
            if isHovering {
                hovered = placement
            } else if hovered == placement {
                hovered = nil
            }
        }
        .help(placement.positionTitle)
        .accessibilityLabel(placement.positionTitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The clip's speed: five presets and a last segment for any other speed.
/// That segment shows the custom speed when there is one (an ellipsis
/// otherwise), and clicking it turns it into a small text box in place,
/// so the row never changes height.
struct StudioClipSpeedPicker: View {
    let model: RecordingStudioModel
    let clip: RecordingClipSegment

    private enum Slot: Hashable {
        case preset(Double)
        case custom
    }

    private static let presets: [Double] = [1, 1.5, 2, 3, 4]
    private static let customWidth: CGFloat = 54
    private static let format = InspectorValueFormat.magnification(fractionDigits: 2)

    @State private var isEditing = false
    @State private var draft = ""
    @State private var selection: TextSelection?
    @FocusState private var isFieldFocused: Bool

    private var customSpeed: Double? {
        Self.presets.contains { abs($0 - clip.speed) < 0.001 } ? nil : clip.speed
    }

    var body: some View {
        InspectorSegmented(
            options: Self.presets.map(Slot.preset) + [.custom],
            isSelected: { slot in
                switch slot {
                case .preset(let speed): !isEditing && abs(speed - clip.speed) < 0.001
                case .custom: isEditing || customSpeed != nil
                }
            },
            onTap: { slot in
                switch slot {
                case .preset(let speed):
                    endEditing(commit: false)
                    model.setClipSpeed(speed, forClipID: clip.id)
                case .custom:
                    beginEditing()
                }
            },
            label: { slot in
                switch slot {
                case .preset(let speed):
                    Text(RecordingClipSegment.speedTitle(speed))
                        .font(.inspectorSegment)
                case .custom:
                    // Wider than the presets, and the same width in every
                    // state, so "2.22×" has room and nothing shifts as it
                    // turns into a text box and back.
                    customLabel
                        .frame(minWidth: Self.customWidth)
                }
            }
        )
        .help("Speed of the clip under the playhead. Audio speeds up with it. The last segment takes any speed from 1× to 8×.")
        // Moving to another clip drops a half-typed speed rather than
        // landing it on the wrong clip.
        .onChange(of: clip.id) { _, _ in endEditing(commit: false) }
        .onChange(of: isFieldFocused) { _, focused in
            if !focused, isEditing { endEditing(commit: true) }
        }
    }

    @ViewBuilder
    private var customLabel: some View {
        if isEditing {
            TextField("Speed", text: $draft, selection: $selection)
                .textFieldStyle(.plain)
                .font(.inspectorSegment.monospacedDigit())
                .multilineTextAlignment(.center)
                .padding(.horizontal, 4)
                .focused($isFieldFocused)
                // Focused once it exists: asking before it's in the
                // hierarchy does nothing.
                .onAppear { isFieldFocused = true }
                .onSubmit { endEditing(commit: true) }
                .onExitCommand { endEditing(commit: false) }
                .accessibilityLabel("Custom speed")
        } else if let customSpeed {
            Text(RecordingClipSegment.speedTitle(customSpeed))
                .font(.inspectorSegment.monospacedDigit())
                .accessibilityLabel("Custom speed, \(RecordingClipSegment.speedTitle(customSpeed))")
        } else {
            Image(systemName: "ellipsis")
                .font(.system(size: 11, weight: .semibold))
                .accessibilityLabel("Custom speed")
        }
    }

    private func beginEditing() {
        guard !isEditing else { return }
        let text = Self.format.editingString(for: CGFloat(clip.speed))
        draft = text
        selection = TextSelection(range: text.startIndex..<text.endIndex)
        isEditing = true
    }

    private func endEditing(commit: Bool) {
        guard isEditing else { return }
        isEditing = false
        isFieldFocused = false
        guard commit, let parsed = Self.format.parse(draft) else { return }
        let speed = (Double(parsed) * 100).rounded() / 100
        guard speed.isFinite else { return }
        model.setClipSpeed(speed, forClipID: clip.id)
    }
}
