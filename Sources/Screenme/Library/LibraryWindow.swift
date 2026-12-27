import SwiftUI

/// Every capture, found by text, app or category.
@MainActor
enum LibraryWindow {
    static func show() {
        CaptureHistory.shared.prune()
        Task { await LibraryIndex.shared.load() }
        let window = WindowPresenter.shared.show("library", title: "Library", size: CGSize(width: 1180, height: 740),
                                                 style: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]) {
            LibraryView(model: LibraryModel(history: .shared, index: .shared))
        }
        window.setFrameAutosaveName("ScreenmeLibraryWindow")
    }
}

/// Sections on the left, the captures, and what is known of the selected one on the right.
private struct LibraryView: View {
    @StateObject private var model: LibraryModel
    @AppStorage(Pref.libraryLayout.name) private var layout = Pref.libraryLayout.defaultValue
    @AppStorage(Pref.libraryInspector.name) private var showsInspector = Pref.libraryInspector.defaultValue
    @FocusState private var searching: Bool

    init(model: @autoclosure @escaping () -> LibraryModel) { _model = StateObject(wrappedValue: model()) }

    var body: some View {
        HStack(spacing: 0) {
            LibrarySidebar(model: model, index: model.index)
                .frame(width: 200)
                .background(Palette.workspace.ignoresSafeArea())
            VStack(spacing: 0) {
                header
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Palette.panel.ignoresSafeArea())
            if showsInspector {
                Divider().ignoresSafeArea()
                LibraryInspector(model: model)
                    .frame(width: 260)
                    .background(Palette.panel.ignoresSafeArea())
            }
        }
        .frame(minWidth: 860, minHeight: 480)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 1) {
                Text(model.title).font(.dsTitle).lineLimit(1)
                Text(count).font(.dsCaption).foregroundStyle(Palette.secondaryLabel).monospacedDigit()
            }
            Spacer(minLength: Space.m)
            searchField
            GlassMenuButton(title: model.sort.title, help: "Sort") {
                Picker("Sort", selection: $model.sort) { ForEach(LibrarySort.allCases) { Text($0.title).tag($0) } }
                    .pickerStyle(.inline)
                    .labelsHidden()
            }
            GlassIconButton(systemImage: layout == .grid ? "list.bullet" : "square.grid.2x2",
                            help: layout == .grid ? "Show as List" : "Show as Grid") { layout = layout == .grid ? .list : .grid }
            GlassIconButton(systemImage: "sidebar.right", help: showsInspector ? "Hide Details" : "Show Details") { showsInspector.toggle() }
        }
        .padding(.horizontal, Space.xl)
        .padding(.bottom, Space.m)
    }

    private var count: String {
        let count = model.entries.count
        return "\(count.formatted()) \(count == 1 ? "capture" : "captures")" + (model.selection.count > 1 ? ", \(model.selection.count) selected" : "")
    }

    private var searchField: some View {
        HStack(spacing: Space.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(Palette.secondaryLabel)
            TextField("Search text and apps", text: $model.query)
                .textFieldStyle(.plain)
                .focused($searching)
                .onExitCommand { model.query = "" }
            if !model.query.isEmpty {
                Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.tertiaryLabel) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, Space.m)
        .frame(minWidth: 120, maxWidth: 210)
        .frame(height: GlassMetrics.buttonSize)
        .background(Palette.fill, in: Capsule())
        .background { Button("Search") { searching = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true) }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if model.counts[.all] == 0 {
            ContentUnavailableView("No captures yet", systemImage: "photo.on.rectangle.angled",
                                   description: Text("Screenshots and recordings you take will show up here."))
        } else if model.entries.isEmpty {
            if model.query.isEmpty {
                ContentUnavailableView("Nothing here yet", systemImage: "square.stack.3d.up")
            } else {
                ContentUnavailableView.search(text: model.query)
            }
        } else {
            LibraryGrid(model: model, entries: model.entries, layout: layout, tokens: model.tokens, selection: model.selection, isRenaming: model.isRenaming)
        }
    }
}

// MARK: - Sidebar

private struct LibrarySidebar: View {
    @ObservedObject var model: LibraryModel
    @ObservedObject var index: LibraryIndex

    var body: some View {
        VStack(spacing: 0) {
            // A native list: clicking a row or using the arrow keys selects it.
            List(selection: Binding<LibrarySection?>(get: { model.section }, set: { if let new = $0 { model.section = new } })) {
                row("All", symbol: "square.stack.3d.up", .all)
                row("Screenshots", symbol: "photo", .screenshots)
                row("Recordings", symbol: "video", .recordings)
                if !model.categories.isEmpty {
                    Section("Categories") {
                        ForEach(model.categories) { row($0.title, symbol: $0.symbol, .category($0)) }
                    }
                }
                Section("Apps") {
                    ForEach(model.apps) { app in
                        Label { Text(app.source.app).lineLimit(1) } icon: { AppIcon(bundleID: app.source.bundleID) }
                            .badge(app.count)
                            .tag(LibrarySection.app(app.id))
                    }
                    if model.apps.isEmpty {
                        Text("Your next captures are grouped here by app. Earlier ones did not keep theirs.")
                            .font(.dsCaption)
                            .foregroundStyle(Palette.secondaryLabel)
                            // A sidebar list keeps its rows to one line.
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                            .selectionDisabled()
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            if let status {
                HStack(spacing: Space.m) {
                    ProgressView().controlSize(.mini)
                    Text(status).font(.dsCaption).foregroundStyle(Palette.secondaryLabel).monospacedDigit()
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Space.xl)
                .padding(.vertical, Space.l)
                .help("Happens on this Mac, in the background. It waits while you record, or when the Mac is hot or in Low Power Mode.")
            }
        }
    }

    private var status: String? {
        if index.toRead > 0 { return "\(index.toRead) to read" }
        if index.toSort > 0 { return "\(index.toSort) to sort" }
        return nil
    }

    private func row(_ title: String, symbol: String, _ section: LibrarySection) -> some View {
        Label { Text(title).lineLimit(1) } icon: { Image(systemName: symbol).frame(width: 20) }
            .listItemTint(.monochrome)
            .badge(model.counts[section] ?? 0)
            .tag(section)
    }
}

private struct AppIcon: View {
    let bundleID: String?
    @State private var icon: NSImage?

    var body: some View {
        Group {
            if let icon { Image(nsImage: icon).resizable() } else { Image(systemName: "app") }
        }
        .frame(width: 16, height: 16)
        .task(id: bundleID) {
            icon = bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.map { NSWorkspace.shared.icon(forFile: $0.path) }
        }
    }
}
