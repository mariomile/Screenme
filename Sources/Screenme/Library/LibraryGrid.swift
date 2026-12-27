import Quartz
import SwiftUI

/// The captures, as a justified grid or a list. An `NSCollectionView`: it reuses its tiles, so thousands of captures
/// scroll like ten, and it brings selection, arrow keys and dragging many files out. Adapted from Screendrop (CC0).
struct LibraryGrid: NSViewRepresentable {
    let model: LibraryModel
    let entries: [LibraryEntry]
    let layout: LibraryLayout
    let tokens: [String]
    let selection: Set<UUID>
    let isRenaming: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let collection = LibraryCollectionView()
        // Installing the layout sets up the reuse queue: the cell is registered after it.
        collection.collectionViewLayout = LibraryCollectionLayout()
        collection.register(LibraryCell.self, forItemWithIdentifier: LibraryCell.identifier)
        collection.autoresizingMask = [.width]
        collection.backgroundColors = [.clear]
        collection.isSelectable = true
        collection.allowsMultipleSelection = true
        collection.setAccessibilityLabel("Captures")
        collection.setDraggingSourceOperationMask(.copy, forLocal: false)
        collection.setDraggingSourceOperationMask([], forLocal: true)
        collection.dataSource = context.coordinator
        collection.delegate = context.coordinator
        collection.model = model
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = collection
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let collection = scroll.documentView as? LibraryCollectionView,
              let flow = collection.collectionViewLayout as? LibraryCollectionLayout else { return }
        let coordinator = context.coordinator, old = coordinator.grid
        coordinator.grid = self
        coordinator.isUpdating = true
        defer { coordinator.isUpdating = false }

        let aspects = entries.map(\.aspect)
        if flow.style != layout || flow.aspects != aspects {
            (flow.style, flow.aspects) = (layout, aspects)
            flow.invalidateLayout()
        }
        if collection.numberOfItems(inSection: 0) != entries.count || old.layout != layout || old.entries.map(\.id) != entries.map(\.id) {
            collection.reloadData()
        } else {
            // The same captures: only what is known of them may have changed.
            for path in collection.indexPathsForVisibleItems() {
                (collection.item(at: path) as? LibraryCell)?.show(entries[path.item], layout: layout, tokens: tokens)
            }
        }

        let paths = Set(entries.indices.filter { selection.contains(entries[$0].id) }.map { IndexPath(item: $0, section: 0) })
        if collection.selectionIndexPaths != paths {
            collection.selectionIndexPaths = paths
            // One selected from elsewhere, like Similar, comes into view. One that only moved, as captures arrive, does not.
            if old.selection != selection, paths.count == 1 { collection.scrollToItems(at: paths, scrollPosition: .nearestHorizontalEdge) }
        }
        if old.selection != selection { collection.reloadPreview() }
        // The name field is gone and nothing took its place: the keys are the grid's again.
        if old.isRenaming, !isRenaming {
            DispatchQueue.main.async { if let window = collection.window, window.firstResponder === window { window.makeFirstResponder(collection) } }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate {
        var grid: LibraryGrid
        var isUpdating = false

        init(_ grid: LibraryGrid) { self.grid = grid }

        func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { grid.entries.count }

        func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
            let cell = collectionView.makeItem(withIdentifier: LibraryCell.identifier, for: indexPath)
            (cell as? LibraryCell)?.show(grid.entries[indexPath.item], layout: grid.layout, tokens: grid.tokens)
            return cell
        }

        func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) { selectionChanged(collectionView) }
        func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) { selectionChanged(collectionView) }

        private func selectionChanged(_ collection: NSCollectionView) {
            guard !isUpdating else { return }
            grid.model.selection = Set(collection.selectionIndexPaths.map { grid.entries[$0.item].id })
        }

        func collectionView(_ collectionView: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with event: NSEvent) -> Bool { true }

        /// A drag that starts on a selected capture takes the whole selection.
        func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> (any NSPasteboardWriting)? {
            grid.entries[indexPath.item].item.outgoingFile() as NSURL
        }
    }
}

/// Keys, double-click, context menu and Quick Look.
final class LibraryCollectionView: NSCollectionView, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    weak var model: LibraryModel?
    /// Where a run of selected captures started and where the arrow keys are now.
    private var anchor = 0, cursor = 0

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // The arrow keys and Space work at once, unless the user is already typing a search.
        guard let window, !(window.firstResponder is NSText) else { return }
        DispatchQueue.main.async { [weak self] in _ = self.map { $0.window?.makeFirstResponder($0) } }
    }

    /// The preview must not outlive the grid it asks for captures.
    override func viewWillMove(toWindow window: NSWindow?) {
        super.viewWillMove(toWindow: window)
        guard window == nil, let panel = shownPreview else { return }
        endPreviewPanelControl(panel)
        panel.orderOut(nil)
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if let path = indexPathForItem(at: convert(event.locationInWindow, from: nil)) {
            cursor = path.item
            if !event.modifierFlags.contains(.shift) { anchor = cursor }
        }
        if event.clickCount == 2, indexPathForItem(at: convert(event.locationInWindow, from: nil)) != nil { open() }
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        switch (event.keyCode, flags) {
        case (49, []): togglePreview()
        case (36, []): model?.startRenaming()
        case (51, .command): model?.perform(.trash)
        case (123...126, []), (123...126, .shift): moveSelection(event.keyCode, extending: flags == .shift)
        default:
            if flags == .command, event.charactersIgnoringModifiers == "c" { model?.perform(.copy) } else { super.keyDown(with: event) }
        }
    }

    /// Left and right go through the captures in order, across rows; up and down go to the nearest one in the next row.
    /// AppKit's own arrows look for the nearest tile, which in rows of uneven tiles skips some.
    private func moveSelection(_ key: UInt16, extending: Bool) {
        let count = numberOfItems(inSection: 0)
        guard count > 0, let layout = collectionViewLayout as? LibraryCollectionLayout else { return }
        if let only = selectionIndexPaths.first, selectionIndexPaths.count == 1 { (anchor, cursor) = (only.item, only.item) }
        if selectionIndexPaths.isEmpty {
            (anchor, cursor) = (0, 0)
        } else {
            cursor = min(cursor, count - 1)
            switch key {
            case 123: cursor = max(cursor - 1, 0)
            case 124: cursor = min(cursor + 1, count - 1)
            default: cursor = layout.item(nextTo: cursor, down: key == 125)
            }
            if !extending { anchor = cursor }
        }
        let paths = Set((min(anchor, cursor)...max(min(anchor, count - 1), cursor)).map { IndexPath(item: $0, section: 0) })
        selectionIndexPaths = paths
        delegate?.collectionView?(self, didSelectItemsAt: paths)
        scrollToItems(at: [IndexPath(item: cursor, section: 0)], scrollPosition: .nearestHorizontalEdge)
    }

    @objc func copy(_ sender: Any?) { model?.perform(.copy) }

    /// Double-click opens the editor; a GIF, which has none, is previewed.
    private func open() {
        guard let model, let entry = model.selected.first, model.selection.count == 1 else { return }
        CaptureAction.edit.isAvailable(for: entry.item.kind) ? model.perform(.edit) : togglePreview()
    }

    // MARK: Context menu

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let model, let path = indexPathForItem(at: convert(event.locationInWindow, from: nil)) else { return nil }
        if !selectionIndexPaths.contains(path) {
            selectionIndexPaths = [path]
            delegate?.collectionView?(self, didSelectItemsAt: [path])
        }
        let entries = model.selected
        let sections = entries.count == 1 ? sections(for: entries[0].item) : sections(for: entries.map(\.item))
        let menu = NSMenu()
        for section in sections where !section.isEmpty {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            section.forEach(menu.addItem)
        }
        return menu
    }

    private func sections(for item: CaptureItem) -> [[NSMenuItem]] {
        let perform: (CaptureAction) -> Void = { [weak model] in model?.perform($0) }
        return [
            [NSMenuItem(title: "Quick Look", symbol: "eye", toolTip: "Shows it large, without opening it. Space does the same.") { [weak self] in self?.togglePreview() },
             NSMenuItem(title: "Rename", symbol: "character.cursor.ibeam", toolTip: "Gives it a name. Saved and dragged copies get it too.") { [weak model] in model?.startRenaming() }],
            CaptureAction.menuItems([.copy, .copyForAI, .reportForAI, .copyMarkdown, .copyPath, .save, .saveAs, .reveal, .share, .uploadLink],
                                    for: item, perform: perform),
            CaptureAction.menuItems([.edit, .pin], for: item, perform: perform),
            CaptureAction.menuItems([.trash], for: item, perform: perform),
        ]
    }

    private func sections(for items: [CaptureItem]) -> [[NSMenuItem]] {
        let actions = LibraryModel.actionsForMany.map { action in
            NSMenuItem(title: action.title(for: .image), symbol: action.symbol(for: .image), toolTip: "") { [weak model] in model?.perform(action) }
        }
        return [ImageJoin.available(for: items).map { join in
            NSMenuItem(title: join.title, symbol: join.symbol, toolTip: join.help) { join.perform(items) }
        }, actions]
    }

    // MARK: Quick Look

    /// The preview, while it shows this grid's captures.
    private var shownPreview: QLPreviewPanel? {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.dataSource === self else { return nil }
        return panel
    }

    func reloadPreview() { shownPreview?.reloadData() }

    private func togglePreview() {
        guard let panel = QLPreviewPanel.shared(), model?.selection.isEmpty == false else { return }
        panel.isVisible ? panel.orderOut(nil) : panel.makeKeyAndOrderFront(nil)
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
    }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { model?.selected.count ?? 0 }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        model.flatMap { $0.selected.indices.contains(index) ? $0.selected[index].item.url as NSURL : nil }
    }

    /// The arrow keys go on moving through the grid while the preview is open.
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown, (123...126).contains(event.keyCode) else { return false }
        keyDown(with: event)
        return true
    }

    /// Where the preview grows from.
    func previewPanel(_ panel: QLPreviewPanel!, sourceFrameOnScreenFor item: (any QLPreviewItem)!) -> NSRect {
        guard let path = selectionIndexPaths.first, let tile = self.item(at: path)?.view, let window else { return .zero }
        return window.convertToScreen(tile.convert(tile.bounds, to: nil))
    }
}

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
