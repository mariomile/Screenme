import AppKit

/// The grid is justified like a photo library: each capture keeps its shape and every full row spans the width.
/// The list is one row per capture. Frames are worked out once per change and searched by position, so scrolling costs
/// the same however many there are.
final class LibraryCollectionLayout: NSCollectionViewLayout {
    var style = LibraryLayout.grid
    /// Width over height of each capture, in order.
    var aspects: [CGFloat] = []

    private static let rowHeight: CGFloat = 150
    private static let listRowHeight: CGFloat = 60
    private static let margins = NSEdgeInsets(top: 4, left: 12, bottom: 20, right: 12)
    /// Between two tiles; each also has `LibraryTile.inset` around its picture.
    private static let gap: CGFloat = 2
    /// Panoramas and very tall captures are fitted into these bounds instead of becoming slivers.
    private static let shapes: ClosedRange<CGFloat> = 0.6...2.4

    private var frames: [CGRect] = []
    private var size = CGSize.zero

    override func prepare() {
        super.prepare()
        let width = max(200, collectionView?.enclosingScrollView?.contentSize.width ?? 800)
        frames = style == .grid ? Self.grid(aspects, width: width) : aspects.indices.map {
            CGRect(x: Self.margins.left, y: Self.margins.top + CGFloat($0) * (Self.listRowHeight + Self.gap),
                   width: width - Self.margins.left - Self.margins.right, height: Self.listRowHeight)
        }
        size = CGSize(width: width, height: (frames.last?.maxY ?? 0) + Self.margins.bottom)
    }

    static func grid(_ aspects: [CGFloat], width: CGFloat) -> [CGRect] {
        let chrome = LibraryTile.inset * 2, usable = width - margins.left - margins.right
        var frames: [CGRect] = [], row: [CGFloat] = [], y = margins.top

        func place(height: CGFloat, fills: Bool) {
            var x = margins.left
            for (index, aspect) in row.enumerated() {
                // The last tile of a full row takes up the rounding, so the row ends flush.
                let tile = fills && index == row.count - 1 ? margins.left + usable - x : (aspect * height + chrome).rounded(.down)
                frames.append(CGRect(x: x, y: y, width: tile, height: (height + chrome).rounded()))
                x += tile + gap
            }
            y += (height + chrome).rounded() + gap
            row = []
        }

        for aspect in aspects {
            row.append(min(max(aspect, shapes.lowerBound), shapes.upperBound))
            let fixed = CGFloat(row.count) * chrome + CGFloat(row.count - 1) * gap, total = row.reduce(0, +)
            if total * rowHeight + fixed >= usable { place(height: max(40, (usable - fixed) / total), fills: true) }
        }
        if !row.isEmpty { place(height: rowHeight, fills: false) }
        return frames
    }

    override var collectionViewContentSize: NSSize { size }

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        // Rows go down, so maxY never decreases: find the first one in `rect` by halves.
        var low = 0, high = frames.count
        while low < high {
            let middle = (low + high) / 2
            if frames[middle].maxY < rect.minY { low = middle + 1 } else { high = middle }
        }
        return frames.indices[low...].prefix { frames[$0].minY <= rect.maxY }.map(attributes)
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        frames.indices.contains(indexPath.item) ? attributes(indexPath.item) : nil
    }

    /// The capture in the row above or below `index` closest to under it; `index` itself in the first or last row.
    func item(nextTo index: Int, down: Bool) -> Int {
        let from = frames[index]
        let others = frames.indices.filter { down ? frames[$0].minY > from.minY : frames[$0].minY < from.minY }
        guard let row = (down ? others.first : others.last).map({ frames[$0].minY }) else { return index }
        return others.filter { frames[$0].minY == row }.min { abs(frames[$0].midX - from.midX) < abs(frames[$1].midX - from.midX) } ?? index
    }

    private func attributes(_ index: Int) -> NSCollectionViewLayoutAttributes {
        let attributes = NSCollectionViewLayoutAttributes(forItemWith: IndexPath(item: index, section: 0))
        attributes.frame = frames[index]
        return attributes
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: NSRect) -> Bool { newBounds.width != size.width }
}
