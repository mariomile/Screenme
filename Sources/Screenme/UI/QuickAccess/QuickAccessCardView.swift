import AppKit
import SwiftUI

/// What a card shows: the capture, its preview, and whether the pointer or a drag is on it.
@MainActor
final class CardModel: ObservableObject {
    let item: CaptureItem
    @Published var thumbnail: NSImage?
    @Published var duration: String?
    @Published var hovering = false
    @Published var dragging = false
    /// The capture's file, still being written while the card shows a preview from memory.
    let file: Task<URL, Error>
    /// True once `file` is on disk. A drag must start from the mouse event itself and cannot wait for the file,
    /// so it starts only once this is set.
    private(set) var canDrag = false

    init(item: CaptureItem, preview: CGImage?, file: Task<URL, Error>) {
        self.item = item
        self.file = file
        thumbnail = preview.map { NSImage(cgImage: $0, size: .zero) }
    }

    /// Runs `work` once the file is written. When writing failed `work` never runs and the error is returned.
    @discardableResult
    func whenWritten(_ work: () async -> Void) async -> Error? {
        do {
            _ = try await file.value
        } catch {
            return error
        }
        canDrag = true
        await work()
        return nil
    }

    func reload() async {
        let preview = await Thumbnails.make(for: item, maxPixelSize: 720)
        thumbnail = preview.map { NSImage(cgImage: $0.image, size: .zero) }
        if item.kind == .video { duration = preview?.duration.map { Duration.format($0) } }
    }
}

/// The card's face: the preview, and on hover Copy and the hand-off to an agent over it, with Edit, OCR, Save, Pin and Share
/// named in a strip along the bottom.
struct QuickAccessCardView: View {
    @ObservedObject var model: CardModel
    let size: CGSize
    weak var card: QuickAccessCard?

    private var showsControls: Bool { model.hovering && !model.dragging }

    var body: some View {
        ZStack {
            Rectangle().fill(Color(nsColor: .controlBackgroundColor))
            if let thumbnail = model.thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .transition(.opacity)
            } else {
                ProgressView().controlSize(.small)
            }

            CardInputSurface(model: model, card: card)

            if showsControls { controls }

            if model.item.kind == .video, let duration = model.duration {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Label(duration, systemImage: "video.fill")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(.black.opacity(0.65), in: Capsule())
                    }
                }
                .padding(8)
                .allowsHitTesting(false)
                .opacity(showsControls ? 0 : 1)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.30), radius: 14, x: 0, y: 6)
        .shadow(color: .black.opacity(0.14), radius: 2, x: 0, y: 1)
        .opacity(model.dragging ? 0.4 : 1)
        .padding(QuickAccess.inset)
        .animation(.fade, value: showsControls)
        .animation(.fade, value: model.thumbnail == nil)
    }

    private var controls: some View {
        VStack(spacing: 0) {
            HStack {
                SymbolButton("Close", symbol: "xmark", help: "Hides this card. The capture stays in the Library.", style: .circle) {
                    card?.dismiss()
                }
                Spacer()
            }
            .padding(Space.m)
            Spacer(minLength: 0)
            HStack(spacing: Space.s) {
                pill(.copy)
                pill(.copyForAI, prominent: true)
                pill(.reportForAI, prominent: true)
            }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                ForEach([CaptureAction.edit, .copyText, .save, .pin, .share].filter { $0.isAvailable(for: model.item.kind) }, id: \.self) { tile($0) }
            }
            .frame(height: 40)
            .background(Palette.panel)
        }
        // The picture stays in sight, dimmed enough for the buttons to stand out.
        .background(Color.black.opacity(0.35).allowsHitTesting(false))
        .transition(.opacity)
    }

    @ViewBuilder
    private func pill(_ action: CaptureAction, prominent: Bool = false) -> some View {
        if action.isAvailable(for: model.item.kind) {
            Button(action.title(for: model.item.kind)) { card?.perform(action) }
                .buttonStyle(HUDButtonStyle(.pill(prominent: prominent)))
                .help(action.tooltip(for: model.item.kind))
        }
    }

    private func tile(_ action: CaptureAction) -> some View {
        Button { card?.perform(action) } label: {
            VStack(spacing: Space.xxs) {
                Image(systemName: action.symbol(for: model.item.kind)).font(.system(size: 13, weight: .medium)).frame(height: 16)
                Text(action.shortTitle(for: model.item.kind)).font(.system(size: 10, weight: .medium))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(HUDButtonStyle(.tool()))
        .help(action.tooltip(for: model.item.kind))
        .accessibilityLabel(action.title(for: model.item.kind))
    }
}
