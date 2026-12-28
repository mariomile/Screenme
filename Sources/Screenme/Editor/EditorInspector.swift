import AppKit
import SwiftUI

/// Over the tools: style controls for the selection or the active tool, crop controls, and actions on the selection.
struct OptionsBar: View {
    @ObservedObject var c: EditorController

    var body: some View {
        if let session = c.mode.crop {
            CropControls(c: c, session: session)
                .padding(.horizontal, Space.xl)
        } else {
            HStack(spacing: Space.l) {
                if let kind = c.contextKind, let style = c.contextStyle {
                    // As wide as its controls when they fit, scrolling when they do not.
                    ViewThatFits(in: .horizontal) {
                        StyleControls(c: c, kind: kind, style: style)
                        ScrollView(.horizontal, showsIndicators: false) {
                            StyleControls(c: c, kind: kind, style: style)
                                .padding(.trailing, Space.xl)
                        }
                        // Fades out where there is more to scroll to.
                        .mask(HStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: Space.xl) })
                    }
                } else {
                    Text(c.selection.isEmpty ? "Pick a tool, or click a mark to edit it." : "\(c.selection.count) items selected")
                        .font(.dsCallout)
                        .foregroundStyle(Palette.secondaryLabel)
                }
                if c.selection.count == 1, let annotation = c.selectedAnnotations.first {
                    NoteField(c: c, annotation: annotation)
                }
                if !c.selection.isEmpty { SelectionActions(c: c) }
            }
            .padding(.horizontal, Space.xl)
        }
    }
}

/// The note on the selected annotation: what the user wants done there. Copy for AI lists it; it is not drawn.
private struct NoteField: View {
    @ObservedObject var c: EditorController
    let annotation: Annotation

    var body: some View {
        TextField("Note for AI", text: Binding(get: { annotation.note }, set: setNote))
            .textFieldStyle(.roundedBorder)
            .font(.dsCallout)
            .frame(width: 150)
            .onSubmit { c.focusCanvas() }
            .help(title: "Note for AI", "What you want changed here. Copy for AI lists every note with what it points at; the note is shown here and is not drawn on the image.")
    }

    /// Typing in one note is one undo step.
    private func setNote(_ note: String) {
        let id = annotation.id
        let before = c.checkpoint()
        c.update { s in
            if let i = s.annotations.firstIndex(where: { $0.id == id }) { s.annotations[i].note = note }
        }
        c.commit(since: before, coalesce: "note \(id)")
    }
}

private struct SelectionActions: View {
    @ObservedObject var c: EditorController

    var body: some View {
        HStack(spacing: 2) {
            SymbolButton("Bring forward (⌘])", symbol: "square.3.layers.3d.top.filled",
                         help: "Puts the selected item above the ones it overlaps.") { c.arrange(.forward) }
            SymbolButton("Send backward (⌘[)", symbol: "square.3.layers.3d.bottom.filled",
                         help: "Puts the selected item below the ones it overlaps.") { c.arrange(.backward) }
            SymbolButton("Duplicate (⌘D)", symbol: "plus.square.on.square", help: "Makes a copy of the selected item.") { c.duplicateSelection() }
            SymbolButton("Delete (⌫)", symbol: "trash", help: "Removes the selected item.") { c.deleteSelection() }
        }
    }
}

private struct CropControls: View {
    @ObservedObject var c: EditorController
    let session: CropSession

    var body: some View {
        HStack(spacing: Space.l) {
            Text("Aspect")
                .font(.dsCallout)
                .foregroundStyle(Palette.secondaryLabel)
            Picker("Aspect", selection: Binding(get: { session.aspect }, set: { c.setCropAspect($0) })) {
                ForEach(CropAspect.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 230)
            Button("Reset") { c.resetCropSelection() }
            Button("Cancel") { c.cancelCrop() }
                .keyboardShortcut(.cancelAction)
            Button("Apply Crop") { c.applyCrop() }
                .buttonStyle(.borderedProminent)
        }
    }
}

private struct StyleControls: View {
    @ObservedObject var c: EditorController
    let kind: ToolKind
    let style: ToolStyle
    @State private var showsMore = false

    private func bind<T>(_ keyPath: WritableKeyPath<ToolStyle, T>) -> Binding<T> {
        Binding(get: { style[keyPath: keyPath] }, set: { value in c.updateStyle { $0[keyPath: keyPath] = value } })
    }

    private func slider(_ keyPath: WritableKeyPath<ToolStyle, Double>, in range: ClosedRange<Double>) -> some View {
        EditSlider(c: c, value: style[keyPath: keyPath], range: range) { value in c.applyStyle { $0[keyPath: keyPath] = value } }
            .frame(width: 84)
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.dsCaption).foregroundStyle(Palette.secondaryLabel).fixedSize()
    }

    private var traits: ToolKind.Traits { kind.traits }
    /// Outlined shapes pick a stroke size; filled ones have none.
    private var showsSize: Bool { !traits.sizes.isEmpty && !style.filled }

    var body: some View {
        HStack(spacing: 10) {
            if let group = ToolGroup.visible.first(where: { $0.tools.contains(c.mode.choice) }), group.visibleTools.count > 1 {
                ToolPicker(c: c, group: group)
                if traits.hasColor || showsSize || !choices.isEmpty { divider }
            }
            if traits.hasColor {
                ColorSwatches(c: c, selected: style.color)
            }
            if showsSize {
                divider
                SizePicker(selection: bind(\.sizeIndex))
            }
            if !choices.isEmpty {
                if traits.hasColor { divider }
                ForEach(choices, id: \.self) { option($0) }
            }
            if traits.hasShadow || !refinements.isEmpty {
                SymbolButton("More options", symbol: "slider.horizontal.3", help: moreHelp) { showsMore.toggle() }
                    .popover(isPresented: $showsMore, arrowEdge: .top) { more }
            }
        }
        .padding(.horizontal, 2)
    }

    private var choices: [StyleOption] { traits.options.filter { !$0.isRefinement } }
    private var refinements: [StyleOption] { traits.options.filter(\.isRefinement) }

    private var moreHelp: String {
        let names = refinements.map { option in
            switch option {
            case .outline: "Outline"
            case .rounded: "Rounded corners"
            default: "Opacity"
            }
        } + (traits.hasShadow ? ["Shadow"] : [])
        return names.formatted(.list(type: .and).locale(Locale(identifier: "en"))) + "."
    }

    private var more: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            ForEach(refinements, id: \.self) { option($0) }
            if traits.hasShadow { toggle("Shadow", isOn: bind(\.shadow)) }
        }
        .padding(Space.xl)
    }

    @ViewBuilder
    private func option(_ option: StyleOption) -> some View {
        switch option {
        case .curved:
            Picker("Style", selection: bind(\.curved)) {
                Text("Straight").tag(false)
                Text("Curved").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        case .outline:
            toggle("Outline", isOn: bind(\.outline))
        case .dashed:
            Picker("Style", selection: bind(\.dashed)) {
                Text("Solid").tag(false)
                Text("Dashed").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        case .fill:
            Picker("Fill", selection: bind(\.filled)) {
                Text("Outline").tag(false)
                Text("Filled").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        case .rounded:
            toggle("Rounded corners", isOn: bind(\.rounded))
        case .opacity(let range):
            HStack(spacing: 6) { caption("Opacity"); slider(\.opacity, in: range) }
        case .fontSize:
            HStack(spacing: 6) {
                caption("Size")
                Text("\(Int(style.fontSize))")
                    .font(.system(size: 12).monospacedDigit())
                    .frame(width: 26, alignment: .trailing)
                Stepper("", value: bind(\.fontSize), in: 8...200, step: 2).labelsHidden()
            }
        case .weight:
            Picker("Weight", selection: bind(\.weight)) {
                ForEach(FontWeightChoice.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu).labelsHidden().fixedSize()
        case .backdrop:
            Picker("Backdrop", selection: bind(\.backdrop)) {
                ForEach(TextBackdrop.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        case .intensity(let title):
            HStack(spacing: 8) {
                caption(title)
                slider(\.intensity, in: 0...1)
            }
        case .spotShape:
            Picker("Shape", selection: bind(\.ellipseSpot)) {
                Text("Rectangle").tag(false)
                Text("Ellipse").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        case .dim:
            HStack(spacing: 6) {
                caption("Dim")
                EditSlider(c: c, value: c.state.spotlightDim, range: 0.15...0.95) { c.applySpotlightDim($0) }
                    .frame(width: 120)
            }
        }
    }

    private var divider: some View { Divider().frame(height: 22) }

    private func toggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn).toggleStyle(.checkbox)
    }
}

/// Which tool of the group is in use: Pen or Highlighter, Pixelate or Blur, and the shapes, which show themselves.
private struct ToolPicker: View {
    @ObservedObject var c: EditorController
    let group: ToolGroup

    var body: some View {
        Picker(group.title, selection: Binding(get: { c.mode.choice }, set: { c.pick($0) })) {
            ForEach(group.visibleTools) { tool in
                if group == .shape {
                    Image(systemName: tool.symbol).accessibilityLabel(tool.title).tag(tool)
                } else {
                    Text(tool.title).tag(tool)
                }
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}

private struct SizePicker: View {
    @Binding var selection: Int

    var body: some View {
        Picker("Size", selection: $selection) {
            Text("S").tag(0)
            Text("M").tag(1)
            Text("L").tag(2)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 84)
    }
}

private struct ColorSwatches: View {
    @ObservedObject var c: EditorController
    let selected: RGBA

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(DrawingColors.presets.enumerated()), id: \.offset) { _, color in
                Button {
                    c.updateStyle { $0.color = color }
                } label: {
                    Circle()
                        .fill(color.color)
                        .frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.22), lineWidth: 1))
                        .padding(3)
                        .overlay(
                            Circle().strokeBorder(Color.accentColor, lineWidth: 2)
                                .opacity(isSelected(color) ? 1 : 0)
                        )
                }
                .buttonStyle(.plain)
                .help("Color")
            }
            ColorPicker("Custom color", selection: Binding(
                get: { selected.color },
                set: { new in c.setColor(RGBA(NSColor(new)).with(alpha: 1)) }
            ), supportsOpacity: false)
            .labelsHidden()
            .help("Custom color")
        }
    }

    private func isSelected(_ color: RGBA) -> Bool {
        abs(color.r - selected.r) < 0.004 && abs(color.g - selected.g) < 0.004 && abs(color.b - selected.b) < 0.004
    }
}
