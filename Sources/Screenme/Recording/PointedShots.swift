import AppKit
import SwiftUI

/// Small pictures of what was pinned and drawn on during a recording for an agent, for the recording bar: the user sees
/// that a mark arrived, and how many there are.
@MainActor
final class PointedShots: ObservableObject {
    struct Shot: Identifiable {
        let id = UUID()
        let image: CGImage
        let title: String
    }

    @Published private(set) var shots: [Shot] = []
    /// Bumped by `clear`, so a picture of a thrown-away take is not added to the new one.
    private var take = 0

    /// Takes the picture of a pin or a drawing just recorded in `target`, with the mark on it.
    func add(_ event: RecordingEvent, of target: CaptureTarget, showing overlay: NSWindow) {
        guard let (rect, title) = Self.subject(of: event) else { return }
        let take = self.take, area = target.cocoaFrame.size
        Task {
            // The mark is painted a moment after it is recorded.
            try? await Task.sleep(for: .milliseconds(120))
            guard let screen = try? await Capturer.still(of: target, including: overlay), self.take == take,
                  let image = AIReporter.cropped(screen, to: Self.crop(around: rect, in: area), area: area) else { return }
            shots.append(Shot(image: image.scaledDown(maxWidth: 320, maxHeight: 200), title: title))
        }
    }

    func clear() {
        shots.removeAll()
        take += 1
    }

    private static func subject(of event: RecordingEvent) -> (CGRect, String)? {
        switch event.action {
        case .pin(let number, let point, let element):
            (element?.box.rect ?? CGRect(origin: point, size: .zero), "Pin \(number)" + (element?.name.map { ": \($0)" } ?? ""))
        case .drawing(let tool, _, let box, _):
            (box.rect, tool.title)
        default:
            nil
        }
    }

    /// `rect` with some room around it, in the shape of a thumbnail, inside an area of size `area`.
    static func crop(around rect: CGRect, in area: CGSize) -> CGRect {
        let width = min(max(rect.width + 48, (rect.height + 48) * PointedStrip.ratio, 200), area.width)
        let height = min(width / PointedStrip.ratio, area.height)
        return CGRect(x: min(max(rect.midX - width / 2, 0), area.width - width), y: min(max(rect.midY - height / 2, 0), area.height - height),
                      width: width, height: height)
    }
}

/// The last few pictures on the recording bar, and how many came before them.
struct PointedStrip: View {
    static let ratio: CGFloat = 1.6
    private static let shown = 4

    @ObservedObject var pointed: PointedShots

    var body: some View {
        if !pointed.shots.isEmpty {
            HStack(spacing: Space.xs) {
                if pointed.shots.count > Self.shown {
                    Text("+\(pointed.shots.count - Self.shown)")
                        .font(.dsMicro)
                        .foregroundStyle(Palette.secondaryLabel)
                }
                ForEach(pointed.shots.suffix(Self.shown)) { shot in
                    Image(decorative: shot.image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 30 * Self.ratio, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
                        .hairline(radius: Radius.tile, opacity: 0.2)
                        .help(shot.title)
                        .accessibilityElement()
                        .accessibilityLabel(shot.title)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
            .padding(.horizontal, Space.xs)
            .animation(.panelIfAllowed, value: pointed.shots.count)
        }
    }
}
