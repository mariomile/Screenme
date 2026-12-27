import SwiftUI

/// One reused cell of `LibraryGrid`.
final class LibraryCell: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("LibraryCell")
    private let host = NSHostingView<LibraryTile?>(rootView: nil)

    override func loadView() {
        host.sizingOptions = []
        view = host
    }

    override var isSelected: Bool { didSet { host.rootView?.isSelected = isSelected } }

    func show(_ entry: LibraryEntry, layout: LibraryLayout, tokens: [String]) {
        host.rootView = LibraryTile(entry: entry, layout: layout, tokens: tokens, isSelected: isSelected)
    }

    /// Off screen it holds no picture.
    override func prepareForReuse() {
        super.prepareForReuse()
        host.rootView = nil
    }
}

/// A capture in the grid (its picture) or in the list (picture, title, app and date).
struct LibraryTile: View {
    let entry: LibraryEntry
    let layout: LibraryLayout
    /// The words searched for, marked where they are in the picture.
    let tokens: [String]
    var isSelected: Bool
    @State private var hovering = false

    /// Around the picture; the selection ring runs on its outside.
    static let inset: CGFloat = 5

    var body: some View {
        Group {
            if layout == .grid { picture } else { row }
        }
        .padding(Self.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            let shape = RoundedRectangle(cornerRadius: Radius.nested(inner: Radius.thumbnail, padding: Self.inset), style: .continuous)
            if layout == .grid {
                shape.strokeBorder(isSelected ? Palette.accent : Palette.strongHairline, lineWidth: 2.5).opacity(isSelected || hovering ? 1 : 0)
            } else {
                shape.fill(isSelected ? Palette.selectedFill : hovering ? Palette.fill : .clear)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help(layout == .grid ? entry.title : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.title), \(entry.kindTitle), \(entry.subtitle)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var picture: some View {
        CapturePreview(entry: entry, boxes: tokens.isEmpty ? [] : CaptureSearch.boxes(of: tokens, in: entry.analysis?.lines ?? []))
            .overlay(alignment: .bottomTrailing) {
                if entry.item.kind != .image { badge.padding(Space.s) }
            }
    }

    private var badge: some View {
        HStack(spacing: 3) {
            if let duration = entry.media?.duration {
                Image(systemName: "play.fill").font(.system(size: 7, weight: .bold))
                Text(Duration.format(duration))
            } else {
                Text(entry.kindTitle)
            }
        }
        .font(.dsMicro.monospacedDigit())
        .foregroundStyle(.white)
        .padding(.horizontal, Space.s)
        .frame(height: 18)
        .background(.black.opacity(0.55), in: Capsule())
    }

    private var row: some View {
        HStack(spacing: Space.l) {
            CapturePreview(entry: entry).frame(width: 76)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(entry.title).font(.dsHeadline).foregroundStyle(Palette.label).lineLimit(1)
                Text(CaptureSearch.excerpt(of: entry.analysis?.text, matching: tokens) ?? entry.subtitle)
                    .font(.dsCaption).foregroundStyle(Palette.secondaryLabel).lineLimit(1)
            }
            Spacer(minLength: Space.m)
            Text((entry.media?.duration).map { Duration.format($0) } ?? entry.analysis?.category.title ?? entry.kindTitle)
                .font(.dsCaption.monospacedDigit())
                .foregroundStyle(Palette.secondaryLabel)
                .padding(.trailing, Space.m)
        }
    }
}

/// A capture's thumbnail, whole, with `boxes` (shares of the picture) marked on it.
struct CapturePreview: View {
    let entry: LibraryEntry
    var boxes: [CGRect] = []
    var radius = Radius.thumbnail
    @State private var thumbnail: Thumbnail?

    /// Longest side in pixels: enough for a Retina tile.
    private static let size = 640

    var body: some View {
        ZStack {
            Palette.fill
            if let thumbnail {
                Image(decorative: thumbnail.image, scale: 1)
                    .resizable()
                    .interpolation(.medium)
                    .scaledToFit()
                    .overlay { if !boxes.isEmpty { marks } }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(.rect(cornerRadius: radius, style: .continuous))
        .hairline(radius: radius)
        .task(id: "\(entry.id)#\(entry.revision)") {
            // A reused cell shows the wrong capture until its own is ready: better none.
            thumbnail = Thumbnails.cached(for: entry.item, maxPixelSize: Self.size)
            guard thumbnail == nil else { return }
            let made = await Thumbnails.make(for: entry.item, maxPixelSize: Self.size)
            // The cell may show another capture by now.
            if !Task.isCancelled { thumbnail = made }
        }
    }

    private var marks: some View {
        GeometryReader { picture in
            ForEach(boxes.indices, id: \.self) { index in
                let box = boxes[index]
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Palette.highlight.opacity(0.28))
                    .strokeBorder(Palette.highlight, lineWidth: 1)
                    .frame(width: max(6, box.width * picture.size.width) + 4, height: max(4, box.height * picture.size.height) + 4)
                    .position(x: box.midX * picture.size.width, y: box.midY * picture.size.height)
            }
        }
        .allowsHitTesting(false)
    }
}
