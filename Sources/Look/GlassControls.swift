//
//  GlassControls.swift
//  Ported from Screendrop (CC0).
//
//  Liquid Glass building blocks for chrome: editor toolbars and docks, the
//  floating recording bar, HUDs, the Library's action bar and Settings'
//  buttons. Each control is one glass shape; callers group them in a
//  `GlassEffectContainer` and give each a `glassEffectID` so controls that
//  appear or leave are born out of, and melt back into, their neighbours
//  instead of fading in place.
//
//  The container's spacing must stay below the resting gap between shapes:
//  glass closer than the container spacing merges, so a wider resting gap is
//  what lets a shape settle as its own clean capsule after the morph.
//
//  A selected or prominent control is filled with the system accent
//  (`Palette.accent`, called "inked" below); every other control is clear
//  glass with label-colored glyphs.
//

import AppKit
import SwiftUI

enum GlassMetrics {
    /// Glass closer than this melts together while shapes move.
    static let containerSpacing: CGFloat = 6
    /// Resting gap between neighbouring glass shapes; wider than
    /// `containerSpacing` so settled shapes stand apart.
    static let gap: CGFloat = 8
    /// Small icon buttons in docks and floating bars.
    static let buttonSize: CGFloat = 30
    /// Compact buttons inside forms and lists.
    static let compactHeight: CGFloat = 26
    /// Primary actions, such as an inspector footer's export capsule.
    static let actionHeight: CGFloat = 34
    /// Glyph size inside a `buttonSize` control.
    static let symbolSize: CGFloat = 12
}

private extension Glass {
    /// Clear glass, accent glass when selected or prominent, or a functional tint.
    static func studio(isInked: Bool, tint: Color?, isEnabled: Bool) -> Glass {
        var glass = Glass.regular
        if let tint {
            glass = glass.tint(tint)
        } else if isInked {
            glass = glass.tint(Palette.accent.opacity(isEnabled ? 1 : 0.35))
        }
        return glass.interactive(isEnabled)
    }
}

private func glassForeground(isInked: Bool, tint: Color?, isEnabled: Bool) -> Color {
    if tint != nil { return .white.opacity(isEnabled ? 1 : 0.5) }
    if isInked { return Palette.onAccent.opacity(isEnabled ? 1 : 0.5) }
    return isEnabled ? Palette.label : Palette.disabledLabel
}

// MARK: - Buttons

/// A round glass icon button. `isOn` inks it solid, for the selected tool in
/// a dock. Disabled buttons keep their glass but drop the interactive press
/// response and dim their glyph.
struct GlassIconButton: View {
    let systemImage: String
    let help: String
    var size: CGFloat = GlassMetrics.buttonSize
    var symbolSize: CGFloat = GlassMetrics.symbolSize
    var isOn = false
    /// A functional color such as `Palette.record`; wins over `isOn`.
    var tint: Color? = nil
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: symbolSize, weight: .semibold))
                .foregroundStyle(glassForeground(isInked: isOn, tint: tint, isEnabled: isEnabled))
                .contentTransition(.symbolEffect(.replace.downUp))
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.studio(isInked: isOn, tint: tint, isEnabled: isEnabled), in: .circle)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A glass capsule holding an optional icon and a title. `isProminent` inks
/// it solid for the one primary action of a surface.
struct GlassCapsuleButton: View {
    let title: String
    var systemImage: String? = nil
    var height: CGFloat = GlassMetrics.buttonSize
    var isProminent = false
    /// A functional color such as `Palette.record`; wins over `isProminent`.
    var tint: Color? = nil
    /// A round picture, such as an avatar, at the leading end in place of
    /// a symbol. It sits as far from the capsule's edge as from its top.
    var avatar: Image? = nil
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    private var horizontalPadding: CGFloat { height < 28 ? 11 : 13 }
    private var avatarInset: CGFloat { 4 }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let avatar {
                    avatar
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: height - avatarInset * 2, height: height - avatarInset * 2)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: height < 28 ? 10.5 : GlassMetrics.symbolSize - 1, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace.downUp))
                }
                Text(title)
                    .font(.system(size: height < 28 ? 11.5 : 12, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .contentTransition(.interpolate)
            }
            .foregroundStyle(glassForeground(isInked: isProminent, tint: tint, isEnabled: isEnabled))
            .padding(.leading, avatar == nil ? horizontalPadding : avatarInset)
            .padding(.trailing, horizontalPadding)
            .frame(height: height)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.studio(isInked: isProminent, tint: tint, isEnabled: isEnabled), in: .capsule)
    }
}

/// A glass capsule that opens a menu, drawn like `GlassCapsuleButton` with a
/// quiet chevron so it reads as a choice rather than an action.
struct GlassMenuButton<Content: View>: View {
    let title: String
    var systemImage: String? = nil
    var height: CGFloat = GlassMetrics.buttonSize
    var help: String? = nil
    @ViewBuilder var content: () -> Content

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Menu {
            content()
        } label: {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: GlassMetrics.symbolSize - 1, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: height < 28 ? 11.5 : 12, weight: .semibold))
                    .lineLimit(1)
                    .contentTransition(.interpolate)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Palette.secondaryLabel)
            }
            .foregroundStyle(isEnabled ? Palette.label : Palette.disabledLabel)
            .padding(.horizontal, height < 28 ? 11 : 13)
            .frame(height: height)
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .glassEffect(.regular.interactive(isEnabled), in: .capsule)
        .help(help ?? title)
    }
}

// MARK: - Action capsule

/// A primary action that carries its own job. Idle it reads as a button;
/// running, the capsule fills with ink as its own progress bar and offers
/// Cancel on hover; when the job lands it flashes a check in green before
/// settling back. Collapsed, it folds to an icon-only circle so a sibling
/// action can take the room.
struct GlassActionCapsule: View {
    let title: String
    let systemImage: String
    /// Nil while idle; the job's 0...1 progress while it runs.
    var progress: Double? = nil
    /// Names the running stage ahead of the percentage, e.g. "Uploading".
    var stage: String? = nil
    /// A transient success message, shown with a check on green glass.
    var flash: String? = nil
    var isProminent = false
    var isCollapsed = false
    var height: CGFloat = GlassMetrics.actionHeight
    let action: () -> Void

    @State private var isHovering = false
    @Environment(\.isEnabled) private var isEnabled

    private var isRunning: Bool { progress != nil }

    var body: some View {
        Button(action: action) {
            GeometryReader { proxy in
                let filled = proxy.size.width * min(max(progress ?? 0, 0), 1)
                ZStack(alignment: .leading) {
                    if isRunning {
                        Rectangle()
                            .fill(Palette.accent)
                            .frame(width: filled)
                            .frame(maxHeight: .infinity)
                            .transition(.opacity)
                    }

                    label.foregroundStyle(baseInk)

                    if isRunning {
                        // The same label in reverse ink, revealed only over
                        // the filled part of the capsule.
                        label
                            .foregroundStyle(Palette.onAccent)
                            .mask(alignment: .leading) {
                                Rectangle().frame(width: filled)
                            }
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
                .clipShape(Capsule())
                .motion(.smooth(duration: 0.35), value: progress)
            }
            .frame(height: height)
            .frame(minWidth: height, maxWidth: isCollapsed ? height : .infinity)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(glass, in: .capsule)
        .onHover { isHovering = $0 }
        .help(helpText)
        .accessibilityLabel(helpText)
        .accessibilityValue(
            progress.map { Text($0, format: .percent.precision(.fractionLength(0))) } ?? Text("")
        )
    }

    @ViewBuilder
    private var label: some View {
        ZStack {
            if isCollapsed {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .transition(.blurPop)
            } else if let flash, !isRunning {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text(flash)
                        .font(.system(size: 13, weight: .semibold))
                }
                .transition(AnyTransition(.blurReplace))
            } else if isRunning {
                Text(runningTitle)
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .contentTransition(.numericText())
                    .motion(.morphQuick, value: runningTitle)
                    .transition(AnyTransition(.blurReplace))
            } else {
                HStack(spacing: 6) {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .semibold))
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                }
                .transition(AnyTransition(.blurReplace))
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
    }

    private var runningTitle: String {
        if isHovering { return "Cancel" }
        let percent = (progress ?? 0).formatted(.percent.precision(.fractionLength(0)))
        guard let stage else { return percent }
        return "\(stage) \(percent)"
    }

    private var baseInk: Color {
        if !isEnabled { return isProminent ? Palette.onAccent.opacity(0.5) : Palette.disabledLabel }
        if !isRunning, flash != nil { return .white }
        if !isRunning, isProminent { return Palette.onAccent }
        return Palette.label
    }

    private var glass: Glass {
        var glass = Glass.regular
        if !isRunning {
            if flash != nil, isEnabled {
                glass = glass.tint(Palette.success)
            } else if isProminent {
                glass = glass.tint(Palette.accent.opacity(isEnabled ? 1 : 0.45))
            }
        }
        return glass.interactive(isEnabled)
    }

    private var helpText: String {
        if isRunning { return "Cancel \(title)" }
        return title
    }
}

// MARK: - Small pieces

// MARK: - HUD surface

extension View {
    /// The surface of floating HUDs and toasts: Liquid Glass tinted with `panel`,
    /// so labels and fills stay readable over content of the opposite brightness,
    /// with a hairline so it keeps its edge over content of the same one. The fill under the glass keeps it that way
    /// in a window that is not active, where macOS drops most of the tint.
    func glassHUD(radius: CGFloat = Radius.hud) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return glassEffect(.regular.tint(Palette.panel.opacity(0.7)), in: shape)
            .background(Palette.panel.opacity(0.75), in: shape)
            .overlay { shape.strokeBorder(Color.ink.opacity(0.10), lineWidth: 0.5).allowsHitTesting(false) }
    }
}

// MARK: - Empty state
