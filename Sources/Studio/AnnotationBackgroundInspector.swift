//
//  AnnotationBackgroundInspector.swift
//  Screendrop
//

import AppKit
import SwiftUI

private enum AnnotationBackgroundFillLibrary: CaseIterable, Hashable {
    case color
    case gradient
    case wallpaper

    var title: String {
        switch self {
        case .color: "Color"
        case .gradient: "Gradient"
        case .wallpaper: "Wallpaper"
        }
    }
}

extension AnnotationBackgroundStyle {
    var displayTitle: String {
        switch self {
        case .none: "None"
        case .solid(let color): color.title
        case .gradient(let gradient): gradient.title
        case .customWallpaper(let wallpaper): wallpaper.title
        }
    }
}

/// A background drawn small: the fill itself, or a quiet empty well for none.
struct BackgroundSwatch: View {
    let style: AnnotationBackgroundStyle

    var body: some View {
        switch style {
        case .none:
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .overlay {
                    Image(systemName: "slash.circle")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
        case .solid(let color):
            Rectangle().fill(color.color)
        case .gradient(let gradient):
            Rectangle().fill(LinearGradient(
                colors: gradient.colors.map(\.color),
                startPoint: gradient.startPoint,
                endPoint: gradient.endPoint
            ))
        case .customWallpaper(let wallpaper):
            AnnotationCustomWallpaperPreview(wallpaper: wallpaper, maxPixelSize: 320)
        }
    }
}

/// The background as one row in both editors: its swatch and name. The full
/// picker opens beside the inspector, over the canvas, so hovering a fill
/// shows it on the content right there.
struct InspectorBackgroundRow: View {
    @Binding var style: AnnotationBackgroundStyle
    var rememberedWallpaper: AnnotationCustomWallpaper? = nil
    @Bindable var wallpaperStore: AnnotationWallpaperStore
    var onEditorAction: () -> Void = {}
    let onPickWallpaper: () -> Void
    var onSelectWallpaper: (AnnotationCustomWallpaper) -> Void = { _ in }
    /// A fill the pointer enters (true) or leaves (false).
    let onPreview: (AnnotationBackgroundStyle, Bool) -> Void
    /// The picker closed: drop any preview.
    let onEndPreview: () -> Void
    /// The side of the row the picker opens on.
    var arrowEdge: Edge = .leading

    @State private var isPickerPresented = false
    @State private var isHovering = false
    @Environment(\.inspectorUsesPills) private var usesPills

    var body: some View {
        let swatch = RoundedRectangle(cornerRadius: usesPills ? 10 : 4, style: .continuous)
        return Button {
            onEditorAction()
            isPickerPresented = true
        } label: {
            HStack(spacing: 8) {
                BackgroundSwatch(style: style)
                    .frame(width: usesPills ? 20 : 26, height: usesPills ? 20 : 18)
                    .clipShape(swatch)
                    .overlay {
                        swatch.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                    }

                Text(style.displayTitle)
                    .font(.inspectorValue)
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.leading, usesPills ? 6 : 7)
            .padding(.trailing, usesPills ? 13 : 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .inspectorField()
            .overlay {
                if isHovering || isPickerPresented {
                    RoundedRectangle(
                        cornerRadius: usesPills ? InspectorMetrics.controlHeight / 2 : InspectorMetrics.fieldRadius,
                        style: .continuous
                    )
                    .fill(InspectorControlPalette.hoverFill)
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Choose a background")
        .accessibilityLabel("Background")
        .accessibilityValue(style.displayTitle)
        .popover(isPresented: $isPickerPresented, arrowEdge: arrowEdge) {
            BackgroundPickerPopover(
                style: $style,
                rememberedWallpaper: rememberedWallpaper,
                wallpaperStore: wallpaperStore,
                onPickWallpaper: {
                    isPickerPresented = false
                    onPickWallpaper()
                },
                onSelectWallpaper: onSelectWallpaper,
                onPreview: onPreview,
                onEndPreview: onEndPreview
            )
            // The picker is a panel of its own, with ordinary fields.
            .environment(\.inspectorUsesPills, false)
        }
    }
}

/// Every fill in one scrolling popover. Hovering previews; clicking keeps
/// it; closing without a click leaves the background as it was.
private struct BackgroundPickerPopover: View {
    @Binding var style: AnnotationBackgroundStyle
    let rememberedWallpaper: AnnotationCustomWallpaper?
    @Bindable var wallpaperStore: AnnotationWallpaperStore
    let onPickWallpaper: () -> Void
    let onSelectWallpaper: (AnnotationCustomWallpaper) -> Void
    let onPreview: (AnnotationBackgroundStyle, Bool) -> Void
    let onEndPreview: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Background")
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
                if style != .none {
                    Button("None") {
                        onEndPreview()
                        withAnimation(.morphQuickIfAllowed) { style = .none }
                    }
                    .buttonStyle(.plain)
                    .font(.inspectorValue)
                    .foregroundStyle(.secondary)
                    .onHover { onPreview(.none, $0) }
                    .help("Remove the background")
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)

            ScrollView(.vertical) {
                InspectorBackgroundFillPicker(
                    style: $style,
                    rememberedWallpaper: rememberedWallpaper,
                    wallpaperStore: wallpaperStore,
                    onEditorAction: {},
                    onPickWallpaper: onPickWallpaper,
                    onSelectWallpaper: onSelectWallpaper,
                    onPreview: onPreview
                )
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
        }
        .frame(width: 320, height: 520)
        .background(Palette.panel)
        .presentationBackground(Palette.panel)
        .onDisappear(perform: onEndPreview)
    }
}

/// The background fill browser shared by the annotator and Studio: Color,
/// Gradient and Wallpaper tile grids, with recent wallpapers, built-in packs,
/// and an add tile, laid out one under another. Both editors show it in a
/// popover from their background row.
struct InspectorBackgroundFillPicker: View {
    @Binding var style: AnnotationBackgroundStyle
    /// A wallpaper to keep visible in Recent even when the fill is currently
    /// a color or gradient.
    let rememberedWallpaper: AnnotationCustomWallpaper?
    @Bindable var wallpaperStore: AnnotationWallpaperStore
    let onEditorAction: () -> Void
    let onPickWallpaper: () -> Void
    var onSelectWallpaper: (AnnotationCustomWallpaper) -> Void = { _ in }
    /// Called as the pointer enters (true) and leaves (false) a fill, so a
    /// host can show it before it is picked.
    var onPreview: ((AnnotationBackgroundStyle, Bool) -> Void)? = nil

    private let swatchColumns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 8)
    /// Five recents plus the add tile fill two rows of the shared
    /// three-column wallpaper grid.
    private static let maxVisibleRecentWallpapers = 5
    private let wallpaperColumns = Array(repeating: GridItem(.flexible(), spacing: 7), count: 3)
    /// Packs unfolded past their first row.
    @State private var expandedPackIDs: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: InspectorMetrics.groupSpacing) {
            ForEach(AnnotationBackgroundFillLibrary.allCases, id: \.self) { library in
                if library == .wallpaper {
                    // Wallpapers bring their own labels: Recent and each
                    // pack.
                    unfoldedWallpaperGroup
                } else {
                    VStack(alignment: .leading, spacing: InspectorMetrics.groupLabelSpacing) {
                        InspectorGroupLabel(library.title)
                        fillPicker(for: library)
                    }
                }
            }
        }
    }

    private var customWallpaper: AnnotationCustomWallpaper? {
        if case .customWallpaper(let wallpaper) = style {
            return wallpaper
        }
        return rememberedWallpaper
    }

    @ViewBuilder
    private func fillPicker(for library: AnnotationBackgroundFillLibrary) -> some View {
        switch library {
        case .color:
            LazyVGrid(columns: swatchColumns, spacing: 6) {
                ForEach(AnnotationBackgroundColor.plainPresets) { color in
                    InspectorTile(title: color.title, isSelected: style == .solid(color)) {
                        onEditorAction()
                        style = .solid(color)
                    } content: {
                        Rectangle().fill(color.color)
                    }
                    .onHover { onPreview?(.solid(color), $0) }
                }
                InspectorCustomBackgroundColorTile(style: $style, onSelect: onEditorAction)
            }

        case .gradient:
            LazyVGrid(columns: swatchColumns, spacing: 6) {
                ForEach(AnnotationBackgroundGradient.presets) { gradient in
                    InspectorTile(title: gradient.title, isSelected: style == .gradient(gradient)) {
                        onEditorAction()
                        style = .gradient(gradient)
                    } content: {
                        Rectangle().fill(LinearGradient(
                            colors: gradient.colors.map(\.color),
                            startPoint: gradient.startPoint,
                            endPoint: gradient.endPoint
                        ))
                    }
                    .onHover { onPreview?(.gradient(gradient), $0) }
                }
            }

        case .wallpaper:
            EmptyView()
        }
    }

    /// Every wallpaper source laid out in turn: Recent, then each pack under
    /// its own label.
    private var unfoldedWallpaperGroup: some View {
        VStack(alignment: .leading, spacing: InspectorMetrics.groupSpacing) {
            VStack(alignment: .leading, spacing: InspectorMetrics.groupLabelSpacing) {
                InspectorGroupLabel("Recent")
                recentWallpaperGrid
            }

            ForEach(visiblePacks, id: \.id) { pack in
                VStack(alignment: .leading, spacing: InspectorMetrics.groupLabelSpacing) {
                    packHeader(pack)
                    packContent(pack, limit: expandedPackIDs.contains(pack.id) ? nil : Self.packPreviewCount)
                }
            }
        }
    }

    /// The system pack has nothing to download, so it only shows when this
    /// Mac has at least one system wallpaper on disk.
    private var visiblePacks: [AnnotationWallpaperPack] {
        AnnotationWallpaperPack.builtIn.filter { pack in
            pack.source != .system || !wallpaperStore.wallpapers(for: pack).isEmpty
        }
    }

    /// One row of the three-column wallpaper grid.
    private static let packPreviewCount = 3

    /// The pack's name, with a quiet link that unfolds the rest of its
    /// wallpapers in place when they run past the first row.
    private func packHeader(_ pack: AnnotationWallpaperPack) -> some View {
        let count = wallpaperStore.wallpapers(for: pack).count
        let isExpanded = expandedPackIDs.contains(pack.id)
        return HStack(spacing: 8) {
            InspectorGroupLabel(pack.title)

            Spacer(minLength: 0)

            if count > Self.packPreviewCount {
                Button {
                    withAnimation(.foldIfAllowed) {
                        if isExpanded {
                            expandedPackIDs.remove(pack.id)
                        } else {
                            expandedPackIDs.insert(pack.id)
                        }
                    }
                } label: {
                    Text(isExpanded ? "Show Less" : "Show All \(count)")
                        .font(.inspectorLabel.weight(.medium))
                        .foregroundStyle(Palette.label)
                        .contentTransition(.interpolate)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func packContent(_ pack: AnnotationWallpaperPack, limit: Int? = nil) -> some View {
        let all = wallpaperStore.wallpapers(for: pack)
        let wallpapers = limit.map { Array(all.prefix($0)) } ?? all
        if wallpapers.isEmpty {
            AnnotationWallpaperPackInstallView(
                pack: pack,
                isInstalling: wallpaperStore.isInstalling(pack),
                errorMessage: wallpaperStore.errorMessage(for: pack)
            ) {
                Task { await wallpaperStore.installPack(pack) }
            }
        } else {
            wallpaperGrid(wallpapers)
        }

        if let author = pack.author {
            AnnotationWallpaperCreditView(authorName: author.name, authorURL: author.url)
        }
    }

    private var visibleRecentWallpapers: [AnnotationCustomWallpaper] {
        var wallpapers = wallpaperStore.recentWallpapers
        if let customWallpaper, wallpaperStore.isAvailable(customWallpaper) {
            let selectedURL = customWallpaper.url.standardizedFileURL
            if let selectedIndex = wallpapers.firstIndex(where: {
                $0.url.standardizedFileURL == selectedURL
            }) {
                if selectedIndex >= Self.maxVisibleRecentWallpapers {
                    wallpapers.remove(at: selectedIndex)
                    wallpapers.insert(customWallpaper, at: 0)
                }
            } else {
                wallpapers.insert(customWallpaper, at: 0)
            }
        }
        return Array(wallpapers.prefix(Self.maxVisibleRecentWallpapers))
    }

    private var recentWallpaperGrid: some View {
        LazyVGrid(columns: wallpaperColumns, spacing: 7) {
            wallpaperTiles(visibleRecentWallpapers)

            AnnotationAddWallpaperTile {
                onEditorAction()
                onPickWallpaper()
            }
                .help("Choose wallpaper")
        }
    }

    @ViewBuilder
    private func wallpaperGrid(_ wallpapers: [AnnotationCustomWallpaper]) -> some View {
        LazyVGrid(columns: wallpaperColumns, spacing: 7) {
            wallpaperTiles(wallpapers)
        }
    }

    @ViewBuilder
    private func wallpaperTiles(_ wallpapers: [AnnotationCustomWallpaper]) -> some View {
        ForEach(wallpapers) { wallpaper in
            InspectorTile(
                title: wallpaper.title,
                aspectRatio: 1.35,
                isSelected: isSelectedWallpaper(wallpaper)
            ) {
                selectWallpaper(wallpaper)
            } content: {
                AnnotationCustomWallpaperPreview(wallpaper: wallpaper)
            }
            .onHover { onPreview?(.customWallpaper(wallpaper), $0) }
        }
    }

    private func selectWallpaper(_ wallpaper: AnnotationCustomWallpaper) {
        onEditorAction()
        wallpaperStore.addRecentWallpaper(wallpaper.url)
        onSelectWallpaper(wallpaper)
        style = .customWallpaper(wallpaper)
    }

    private func isSelectedWallpaper(_ wallpaper: AnnotationCustomWallpaper) -> Bool {
        guard case .customWallpaper(let selectedWallpaper) = style else { return false }
        return selectedWallpaper.url.standardizedFileURL == wallpaper.url.standardizedFileURL
    }

}


private struct AnnotationAddWallpaperTile: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: InspectorMetrics.tileRadius, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                .foregroundStyle(.quaternary)
                .aspectRatio(1.35, contentMode: .fit)
                .overlay {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(2.5)
                .contentShape(RoundedRectangle(cornerRadius: InspectorMetrics.tileRadius, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// A tiny, unobtrusive credit linking to the wallpaper pack's author.
private struct AnnotationWallpaperCreditView: View {
    let authorName: String
    let authorURL: URL

    @State private var isHovering = false

    var body: some View {
        Link(destination: authorURL) {
            HStack(spacing: 3) {
                Text("Wallpapers by \(authorName)")
                    .underline(isHovering)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 8, weight: .semibold))
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help("Open \(authorName) on X")
        .onHover { isHovering = $0 }
        .padding(.top, 2)
    }
}

private struct AnnotationWallpaperPackInstallView: View {
    let pack: AnnotationWallpaperPack
    let isInstalling: Bool
    let errorMessage: String?
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: action) {
                HStack(spacing: 8) {
                    if isInstalling {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "icloud.and.arrow.down")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Palette.secondaryLabel)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Download \(pack.title)")
                            .font(.inspectorValue)
                            .foregroundStyle(.primary)
                        Text(pack.subtitle)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .inspectorField(height: 40)
                .overlay {
                    if isHovering && !isInstalling {
                        RoundedRectangle(cornerRadius: InspectorMetrics.fieldRadius, style: .continuous)
                            .fill(Color.primary.opacity(0.04))
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(isInstalling)
            .onHover { isHovering = $0 }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.record)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
