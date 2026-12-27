import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Everything about how the screenshot is presented, in one card at the side of the editor.
struct LookCard: View {
    @ObservedObject var c: EditorController
    /// The parts showing all their controls.
    @State private var open: Set<Part> = []
    @State private var contentHeight: CGFloat = 0
    @State private var namingLook = false
    @State private var lookName = ""

    static let width: CGFloat = 272

    private enum Part { case background, perspective, blur }

    private var settings: BackgroundSettings { c.state.background }

    private enum FillTab: String, CaseIterable, Identifiable {
        case gradient = "Gradient", color = "Color", wallpaper = "Wallpaper", image = "Image"
        var id: String { rawValue }
    }

    private var tab: FillTab {
        switch settings.fill {
        case .gradient: .gradient
        case .solid: .color
        case .wallpaper: .wallpaper
        case .image: .image
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                savedLooks
                background
                frame
                shape
                perspective
                blur
            }
            .padding(Space.xl)
            .motion(.fold, value: open)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: Self.width)
        .frame(maxHeight: contentHeight)
        .background(Palette.panel)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .hairline(radius: Radius.card)
        .shadow(color: .black.opacity(0.14), radius: 14, y: 4)
        .alert("Save Look", isPresented: $namingLook) {
            TextField("Name", text: $lookName)
            Button("Save") {
                let name = lookName.trimmingCharacters(in: .whitespaces)
                c.savePreset(named: name.isEmpty ? "Look \(c.presets.count + 1)" : name)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves the background, frame, perspective and blur, to use on any screenshot.")
        }
    }

    // MARK: Saved looks

    private var savedLooks: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Saved Looks").font(.dsHeadline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.m) {
                    Button {
                        lookName = ""
                        namingLook = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Palette.secondaryLabel)
                            .frame(width: 48, height: 34)
                            .background(Palette.fill, in: RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(title: "Save Look", "Keeps the current settings to use on any screenshot.")

                    ForEach(c.presets) { look in
                        Button { c.applyPreset(look) } label: { SavedLookTile(settings: look.settings, selected: look.settings == settings) }
                            .buttonStyle(.plain)
                            .help(look.name)
                            .accessibilityLabel(look.name)
                            .accessibilityAddTraits(look.settings == settings ? .isSelected : [])
                            .contextMenu { Button("Delete “\(look.name)”", role: .destructive) { c.deletePreset(look) } }
                    }
                }
                .padding(Space.xxs)
            }
            .padding(-Space.xxs)
        }
    }

    // MARK: Background

    private var background: some View {
        part(.background, "Background", value: fillName) {
            FillSwatch(fill: settings.fill)
                .frame(width: 34, height: 22)
                .clipShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
                .hairline(radius: Radius.tile)
        } content: {
            row("Fill") {
                Picker("Fill", selection: Binding(get: { tab }, set: { selectTab($0) })) {
                    ForEach(FillTab.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }

            switch tab {
            case .gradient: gradientGrid
            case .color: colorGrid
            case .wallpaper: wallpaperPreview
            case .image: imageChooser
            }
        }
    }

    private var fillName: String {
        switch settings.fill {
        case .gradient(let id): GradientSpec.spec(id).name
        case .solid: "Color"
        case .wallpaper: "Wallpaper"
        case .image: "Image"
        }
    }

    private var gradientGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
            ForEach(GradientSpec.all) { spec in
                let selected = settings.fill == .gradient(spec.id)
                Button { c.updateBackground { $0.fill = .gradient(spec.id) } } label: {
                    FillSwatch(fill: .gradient(spec.id))
                        .aspectRatio(1.3, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary.opacity(0.15)))
                        .padding(2)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.accent, lineWidth: 2).opacity(selected ? 1 : 0))
                }
                .buttonStyle(.plain)
                .help(spec.name)
                .accessibilityLabel(spec.name)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private var colorGrid: some View {
        let current: RGBA = { if case .solid(let color) = settings.fill { return color } else { return .white } }()
        return VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(Array(SolidSwatches.all.enumerated()), id: \.offset) { _, color in
                    Button { c.updateBackground { $0.fill = .solid(color) } } label: {
                        Circle()
                            .fill(color.color)
                            .aspectRatio(1, contentMode: .fit)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.2)))
                            .padding(2)
                            .overlay(Circle().strokeBorder(Palette.accent, lineWidth: 2).opacity(current == color ? 1 : 0))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(NSColor(color.color).accessibilityName)
                    .accessibilityAddTraits(current == color ? .isSelected : [])
                }
            }
            HStack {
                Text("Custom").font(.dsCallout)
                ColorPicker("Custom background color", selection: Binding(
                    get: { current.color },
                    set: { new in c.setLookColor("background") { $0.fill = .solid(RGBA(NSColor(new)).with(alpha: 1)) } }
                ), supportsOpacity: false)
                .labelsHidden()
            }
        }
    }

    private var wallpaperPreview: some View {
        VStack(alignment: .leading, spacing: 6) {
            FillSwatch(fill: .wallpaper)
                .frame(height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.15)))
            Text("Uses your current desktop picture.")
                .font(.dsCaption).foregroundStyle(Palette.secondaryLabel)
        }
    }

    private var imageChooser: some View {
        VStack(alignment: .leading, spacing: 8) {
            if case .image(let path) = settings.fill {
                FillSwatch(fill: .image(path))
                    .frame(height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.15)))
            }
            Button("Choose Image…") { chooseImage() }
        }
    }

    // MARK: Frame

    private var frame: some View {
        VStack(spacing: Space.m) {
            slider("Padding", settings.padding, 0...40, "\(Int(settings.padding))%") { $0.padding = $1 }
            slider("Corners", settings.cornerRadius, 0...48, "\(Int(settings.cornerRadius))") { $0.cornerRadius = $1 }
            slider("Shadow", settings.shadow, 0...1, percent(settings.shadow)) { $0.shadow = $1 }
            slider("Border", settings.border, BackgroundSettings.borders, settings.border == 0 ? "Off" : String(format: "%.1f%%", settings.border), step: 0.1) {
                $0.border = $1
            }
            if settings.border > 0 {
                row("Border color") {
                    ColorPicker("Border color", selection: Binding(
                        get: { settings.borderColor.color },
                        set: { new in c.setLookColor("border") { $0.borderColor = RGBA(NSColor(new)) } }
                    ))
                    .labelsHidden()
                }
            }
        }
    }

    private var shape: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            row("Shape") {
                Picker("Shape", selection: Binding(get: { settings.aspect }, set: { new in c.updateBackground { $0.aspect = new } })) {
                    ForEach(AspectPreset.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            // Without a fixed shape the background wraps the picture evenly: there is nowhere to move it.
            if settings.aspect != .auto {
                HStack(alignment: .top) {
                    Text("Position").font(.dsCallout)
                    Spacer()
                    AlignmentGrid(selection: settings.alignment) { value in c.updateBackground { $0.alignment = value } }
                }
            }
        }
    }

    // MARK: Perspective

    private var perspective: some View {
        part(.perspective, "Perspective", value: settings.perspective.isActive ? "On" : "Off") {
        } content: {
            let p = settings.perspective
            slider("Turn", p.turn, Perspective.angles, degrees(p.turn), step: 1) { $0.perspective.turn = $1 }
            slider("Tilt", p.tilt, Perspective.angles, degrees(p.tilt), step: 1) { $0.perspective.tilt = $1 }
            slider("Roll", p.roll, Perspective.angles, degrees(p.roll), step: 1) { $0.perspective.roll = $1 }
            slider("Lens", p.lens, Perspective.lenses, degrees(p.lens)) { $0.perspective.lens = $1 }
            slider("Size", p.zoom, Perspective.zooms, percent(p.zoom), step: 0.01) { $0.perspective.zoom = $1 }
            Button("Reset") { c.updateBackground { $0.perspective = Perspective() } }
                .controlSize(.small)
                .disabled(settings.perspective == Perspective())
        }
    }

    // MARK: Progressive blur

    private var blur: some View {
        part(.blur, "Progressive Blur", value: settings.blur.isActive ? "On" : "Off") {
        } content: {
            let b = settings.blur
            slider("Strength", b.strength, 0...1, percent(b.strength), step: 0.01) { $0.blur.strength = $1 }
            if b.isActive {
                Picker("Sharp area", selection: Binding(get: { b.shape }, set: { new in c.updateBackground { $0.blur.shape = new } })) {
                    ForEach(ProgressiveBlur.Shape.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                FocusPad(c: c)
                slider("Focus", b.focus, 0...1, percent(b.focus)) { $0.blur.focus = $1 }
                slider("Softness", b.softness, 0...1, percent(b.softness)) { $0.blur.softness = $1 }
                if b.shape == .band {
                    slider("Angle", b.angle, -90...90, degrees(b.angle)) { $0.blur.angle = $1 }
                }
                Button("Remove") { c.updateBackground { $0.blur = ProgressiveBlur() } }
                    .controlSize(.small)
            }
        }
    }

    // MARK: Rows

    /// A part of the card behind a row with its name and current value; a click on it shows the controls.
    private func part(_ part: Part, _ title: String, value: String, @ViewBuilder preview: () -> some View,
                      @ViewBuilder content: () -> some View) -> some View {
        let isOpen = open.contains(part)
        return VStack(alignment: .leading, spacing: Space.l) {
            Button {
                if isOpen { open.remove(part) } else { open.insert(part) }
            } label: {
                HStack(spacing: Space.m) {
                    Text(title).font(.dsHeadline)
                    Spacer()
                    preview()
                    Text(value).font(.dsCallout).foregroundStyle(Palette.secondaryLabel)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.tertiaryLabel)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(value)
            if isOpen { content() }
        }
    }

    private func row(_ title: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(title).font(.dsCallout)
            Spacer()
            control()
        }
    }

    /// `step` rounds what the slider gives, so that the neutral value can be reached again: a picture turned by a third
    /// of a degree reads 0° and is not flat.
    private func slider(_ title: String, _ value: Double, _ range: ClosedRange<Double>, _ label: String, step: Double? = nil,
                        apply: @escaping (inout BackgroundSettings, Double) -> Void) -> some View {
        HStack(spacing: Space.m) {
            Text(title).font(.dsCallout).frame(width: 58, alignment: .leading)
            EditSlider(c: c, value: value, range: range) { new in
                let value = step.map { (new / $0).rounded() * $0 } ?? new
                c.applyBackground { apply(&$0, value) }
            }
                .controlSize(.small)
                .accessibilityLabel(title)
                .accessibilityValue(label)
            Text(label)
                .font(.dsCaption.monospacedDigit())
                .foregroundStyle(Palette.secondaryLabel)
                .frame(width: 36, alignment: .trailing)
        }
    }

    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
    private func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }

    // MARK: Actions

    private func selectTab(_ tab: FillTab) {
        switch tab {
        case .gradient:
            if case .gradient = settings.fill { return }
            c.updateBackground { $0.fill = .gradient("sunset") }
        case .color:
            if case .solid = settings.fill { return }
            c.updateBackground { $0.fill = .solid(RGBA(hex: 0xF2F2F7)) }
        case .wallpaper:
            c.updateBackground { $0.fill = .wallpaper }
        case .image:
            if case .image = settings.fill { return }
            chooseImage()
        }
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Use as Background"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        BackgroundImages.forget(url.path)
        c.updateBackground { $0.fill = .image(url.path) }
    }
}

// MARK: - Pieces

/// A saved look in small: its background, with the picture as it frames and turns it.
private struct SavedLookTile: View {
    let settings: BackgroundSettings
    let selected: Bool

    var body: some View {
        FillSwatch(fill: settings.fill)
            .frame(width: 48, height: 34)
            .overlay {
                RoundedRectangle(cornerRadius: min(4, settings.cornerRadius / 6), style: .continuous)
                    .fill(.white.opacity(0.9))
                    .shadow(color: .black.opacity(settings.shadow * 0.6), radius: 2, y: 1)
                    .frame(width: 27, height: 18)
                    .rotation3DEffect(.degrees(settings.perspective.turn), axis: (0, 1, 0))
                    .rotation3DEffect(.degrees(-settings.perspective.tilt), axis: (1, 0, 0))
                    .rotationEffect(.degrees(settings.perspective.roll))
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
            .hairline(radius: Radius.tile, opacity: 0.18)
            .overlay {
                RoundedRectangle(cornerRadius: Radius.tile + 2, style: .continuous)
                    .strokeBorder(Palette.accent, lineWidth: 2)
                    .padding(-2)
                    .opacity(selected ? 1 : 0)
            }
    }
}

/// The picture in small, with the middle of the sharp area to drag. One drag is one undo step.
private struct FocusPad: View {
    @ObservedObject var c: EditorController
    @State private var before: EditorController.Checkpoint?
    @State private var picture: CGImage?

    var body: some View {
        let crop = c.state.cropRect
        let center = c.state.background.blur.center
        Color.clear
            .aspectRatio(crop.width / crop.height, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let size = proxy.size
                    if let picture { Image(decorative: picture, scale: 1).resizable() }
                    Circle()
                        .strokeBorder(.white, lineWidth: 2.5)
                        .shadow(color: .black.opacity(0.5), radius: 2)
                        .frame(width: 20, height: 20)
                        .position(x: center.x * size.width, y: center.y * size.height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
            .hairline(radius: Radius.field)
            .contentShape(Rectangle())
            .overlay {
                GeometryReader { proxy in
                    Color.clear.contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { move(to: $0.location, in: proxy.size) }
                            .onEnded { _ in
                                if let before { c.commit(since: before) }
                                before = nil
                            })
                }
            }
            .help("Drag to choose what stays sharp.")
            .accessibilityElement()
            .accessibilityLabel("Sharp area")
            .accessibilityValue("\(Int((center.x * 100).rounded()))% across, \(Int((center.y * 100).rounded()))% down")
            .accessibilityAction(named: "Move Left") { step(-0.1, 0) }
            .accessibilityAction(named: "Move Right") { step(0.1, 0) }
            .accessibilityAction(named: "Move Up") { step(0, -0.1) }
            .accessibilityAction(named: "Move Down") { step(0, 0.1) }
            .frame(maxWidth: .infinity, maxHeight: 180)
            // With its redactions: the screen may be shared.
            .onChange(of: PictureKey(crop: crop, marks: c.state.annotations.filter { $0.kind.isInImage }), initial: true) {
                picture = EditorRenderer.preview(of: c.state, source: c.source, maxPixels: 520)
            }
    }

    private struct PictureKey: Equatable {
        var crop: CGRect
        var marks: [Annotation]
    }

    private func step(_ dx: CGFloat, _ dy: CGFloat) {
        c.updateBackground {
            $0.blur.center.x = min(max($0.blur.center.x + dx, 0), 1)
            $0.blur.center.y = min(max($0.blur.center.y + dy, 0), 1)
        }
    }

    private func move(to p: CGPoint, in size: CGSize) {
        if before == nil { before = c.checkpoint() }
        let center = CGPoint(x: min(max(p.x / size.width, 0), 1), y: min(max(p.y / size.height, 0), 1))
        c.applyBackground { $0.blur.center = center }
        c.notify()
    }
}

/// A small rendering of a background fill.
struct FillSwatch: View {
    let fill: BackgroundFill

    var body: some View {
        switch fill {
        case .gradient(let id):
            let spec = GradientSpec.spec(id)
            let a = spec.angle * .pi / 180
            LinearGradient(colors: spec.colors.map(\.color),
                           startPoint: UnitPoint(x: 0.5 - cos(a) / 2, y: 0.5 - sin(a) / 2),
                           endPoint: UnitPoint(x: 0.5 + cos(a) / 2, y: 0.5 + sin(a) / 2))
        case .solid(let color):
            color.color
        case .wallpaper, .image:
            if let image = BackgroundImages.image(for: fill) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Color.secondary.opacity(0.2)
                    .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
            }
        }
    }
}

private struct AlignmentGrid: View {
    let selection: Alignment9
    let onPick: (Alignment9) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 6), count: 3), spacing: 6) {
            ForEach(Alignment9.allCases, id: \.rawValue) { value in
                let selected = selection == value
                Button { onPick(value) } label: {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(selected ? Palette.accent.opacity(0.18) : Color.primary.opacity(0.06))
                        .frame(width: 34, height: 26)
                        .overlay(
                            Circle()
                                .fill(selected ? Palette.accent : Color.primary.opacity(0.35))
                                .frame(width: 7, height: 7)
                                .offset(x: (value.fx - 0.5) * 16, y: (value.fy - 0.5) * 10)
                        )
                }
                .buttonStyle(.plain)
                .help("Align \(value.title)")
                .accessibilityLabel("Align \(value.title)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

extension Alignment9 {
    var title: String {
        ["top left", "top", "top right", "left", "center", "right", "bottom left", "bottom", "bottom right"][rawValue]
    }
}
