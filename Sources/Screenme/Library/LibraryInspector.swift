import SwiftUI

/// What is known of the selected capture, and what to do with it.
struct LibraryInspector: View {
    @ObservedObject var model: LibraryModel

    var body: some View {
        let selected = model.selected
        switch selected.count {
        case 0:
            Text("Select a capture").font(.dsCallout).foregroundStyle(Palette.secondaryLabel)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case 1:
            CaptureDetails(model: model, entry: selected[0]).id(selected[0].id)
        default:
            SelectionDetails(model: model, entries: selected)
        }
    }
}

// MARK: - One capture

private struct CaptureDetails: View {
    @ObservedObject var model: LibraryModel
    let entry: LibraryEntry
    @State private var name = ""
    @FocusState private var naming: Bool
    @State private var similar: [UUID] = []

    private var item: CaptureItem { entry.item }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    CapturePreview(entry: entry)
                        .frame(width: min(228, 220 * entry.aspect), height: min(228 / entry.aspect, 220))
                        .frame(maxWidth: .infinity)
                    heading
                    if let text = entry.analysis?.text, !text.isEmpty { textInCapture(text) }
                    facts
                    if !similar.isEmpty { similarCaptures }
                }
                .padding(Space.xl)
            }
            actions.padding(Space.xl)
        }
        .task(id: entry.analysis?.modified) { similar = await model.index.similar(to: entry.id) }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if model.isRenaming {
                TextField("Name", text: $name)
                    .font(.dsTitle)
                    .textFieldStyle(.roundedBorder)
                    .focused($naming)
                    .onAppear {
                        name = entry.title
                        // Once the field is in the window: asked for any earlier, the grid keeps the focus.
                        DispatchQueue.main.async { naming = true }
                    }
                    .onSubmit { model.rename(entry, to: name) }
                    .onExitCommand { model.isRenaming = false }
            } else {
                Text(entry.title).font(.dsTitle).lineLimit(3).textSelection(.enabled)
                    .onTapGesture(count: 2) { model.startRenaming() }
                    .help("Double-click to rename")
            }
            FlowLayout(spacingX: Space.xs, spacingY: Space.xs) {
                if let category = entry.analysis?.category { chip(category.title) { model.section = .category(category) } }
                ForEach(entry.analysis?.keywords ?? [], id: \.self) { word in chip(word) { model.query = word } }
            }
        }
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.dsCaption).lineLimit(1).padding(.horizontal, Space.m).frame(height: 22).background(Palette.fill, in: Capsule())
        }
        .buttonStyle(.plain)
        .help("Show captures like this")
    }

    private func textInCapture(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                caption(item.kind == .image ? "Text in the image" : "Text in the recording")
                Spacer()
                Button("Copy") {
                    Clipboard.copyText(text)
                    Toast.show("Text copied", symbol: "text.viewfinder")
                }
                .buttonStyle(.plain)
                .font(.dsCaption)
                .foregroundStyle(Palette.accent)
                .accessibilityLabel("Copy Text")
            }
            Text(text.prefix(600)).font(.dsCallout).lineLimit(6).textSelection(.enabled)
        }
    }

    private var facts: some View {
        VStack(spacing: Space.s) {
            if let source = item.source {
                fact("App", source.app)
                if let window = source.window { fact("Window", window) }
            }
            if let size = entry.size { fact("Size", "\(Int(size.width)) × \(Int(size.height))") }
            if let duration = entry.duration { fact("Length", Duration.format(duration)) }
            fact("Taken", entry.taken)
        }
    }

    private func fact(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(Palette.secondaryLabel)
            Spacer(minLength: Space.l)
            Text(value).lineLimit(1).truncationMode(.middle).help(value)
        }
        .font(.dsCallout)
    }

    private var similarCaptures: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            caption("Similar")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s), count: 3), spacing: Space.s) {
                ForEach(similar.compactMap { id in model.history.items.first { $0.id == id } }.map(model.entry)) { other in
                    Button { model.reveal(other.id) } label: { CapturePreview(entry: other, radius: Radius.tile).frame(height: 48) }
                        .buttonStyle(.plain)
                        .help(other.title)
                        .accessibilityLabel(other.title)
                }
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.dsCaption).foregroundStyle(Palette.secondaryLabel)
    }

    // MARK: Actions

    /// The capture goes to an agent with one click; a GIF, which no agent reads as a report, is copied.
    private var mainAction: CaptureAction {
        switch item.kind {
        case .image: .copyForAI
        case .video: .reportForAI
        case .gif: .copy
        }
    }

    private var actions: some View {
        HStack(spacing: GlassMetrics.gap) {
            GlassActionCapsule(title: mainAction.title(for: item.kind), systemImage: mainAction.symbol(for: item.kind), isProminent: true) {
                model.perform(mainAction)
            }
            ForEach([CaptureAction.edit, .share].filter { $0.isAvailable(for: item.kind) }, id: \.self) { action in
                GlassIconButton(systemImage: action.symbol(for: item.kind), help: action.tooltip(for: item.kind)) { model.perform(action) }
            }
            Menu {
                ForEach(CaptureAction.allCases.filter { $0.isAvailable(for: item.kind) && ![mainAction, .edit, .share].contains($0) }, id: \.self) { action in
                    if action == .trash { Divider() }
                    Button(action.title(for: item.kind), systemImage: action.symbol(for: item.kind),
                           role: action == .trash ? .destructive : nil) { model.perform(action) }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: GlassMetrics.symbolSize, weight: .semibold))
                    .frame(width: GlassMetrics.buttonSize, height: GlassMetrics.buttonSize)
                    .contentShape(Circle())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            .glassEffect(.regular.interactive(), in: .circle)
            .help("More")
            .accessibilityLabel("More")
        }
    }
}

// MARK: - Several captures

private struct SelectionDetails: View {
    @ObservedObject var model: LibraryModel
    let entries: [LibraryEntry]

    var body: some View {
        let items = entries.map(\.item)
        VStack(alignment: .leading, spacing: Space.xl) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s), GridItem(.flexible())], spacing: Space.s) {
                ForEach(entries.prefix(6)) { CapturePreview(entry: $0).frame(height: 80) }
            }
            Text("\(entries.count) captures").font(.dsTitle)
            VStack(alignment: .leading, spacing: Space.m) {
                ForEach(ImageJoin.available(for: items), id: \.self) { join in
                    GlassCapsuleButton(title: join.title, systemImage: join.symbol) { join.perform(items) }.help(join.help)
                }
                ForEach(LibraryModel.actionsForMany, id: \.self) { action in
                    GlassCapsuleButton(title: action.title(for: .image), systemImage: action.symbol(for: .image)) { model.perform(action) }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Several screenshots made into one, opened in the editor.
enum ImageJoin: CaseIterable {
    case beforeAfter, sideBySide, stacked

    /// Only screenshots join, and Before & After takes exactly two.
    static func available(for items: [CaptureItem]) -> [ImageJoin] {
        guard items.count >= 2, items.allSatisfy({ $0.kind == .image }) else { return [] }
        return allCases.filter { $0 != .beforeAfter || items.count == 2 }
    }

    var title: String {
        switch self {
        case .beforeAfter: BeforeAfter.title
        case .sideBySide: "Combine Side by Side"
        case .stacked: "Combine Stacked"
        }
    }

    var symbol: String {
        switch self {
        case .beforeAfter: BeforeAfter.symbol
        case .sideBySide: "rectangle.split.3x1"
        case .stacked: "rectangle.split.1x2"
        }
    }

    var help: String {
        switch self {
        case .beforeAfter: BeforeAfter.help
        case .sideBySide: "Joins the selected screenshots into one image, side by side, and opens it in the editor."
        case .stacked: "Joins the selected screenshots into one image, one above the other, and opens it in the editor."
        }
    }

    @MainActor
    func perform(_ items: [CaptureItem]) {
        switch self {
        case .beforeAfter:
            let pair = items.sorted { $0.date < $1.date }
            ImageCombiner.beforeAfterAndEdit(before: pair[0], after: pair[1])
        case .sideBySide: ImageCombiner.combineAndEdit(items, layout: .sideBySide)
        case .stacked: ImageCombiner.combineAndEdit(items, layout: .stacked)
        }
    }
}
