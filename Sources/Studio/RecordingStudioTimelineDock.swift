//
//  RecordingStudioTimelineDock.swift
//  Screendrop
//
//  The Studio timeline, under the glass tool row it hosts. Three things are
//  always there: the camera line, the film, and the words said over it. Text,
//  effects, camera layouts and audio get a track of their own once there is
//  something on it, so an edit that doesn't use them never makes room for
//  them. Below the row nothing is glass: it is content, on the window's
//  flat ground.
//
//  Cutting is one gesture. A drag across the film or the words, or a click
//  on a phrase or a pause, marks a stretch, and the Cut button over it takes
//  it out; the seam it leaves brings it back (`StudioFilmOverlays`).
//
//  Every edit also has a key that works anywhere in the window
//  (`StudioKeyCommands`).
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum StudioTimelineMetrics {
    /// Between one track and the next, as in the web editor.
    static let trackSpacing: CGFloat = 4
    static let gutterWidth: CGFloat = 40
    /// Between the tracks and the window's edge, so their round ends show.
    static let trailingMargin: CGFloat = 12
    static let playheadLaneHeight: CGFloat = 18
    static let rulerHeight: CGFloat = 20
    /// The playhead's lane and the ruler, above the first track.
    static let headerHeight = playheadLaneHeight + rulerHeight
    /// Room under the last track - with the gap after it, about what the
    /// web editor leaves - which the gutter's line runs through and the
    /// horizontal scroller uses while scrolling.
    static let scrollerGutter: CGFloat = 6
    /// The shortest the tracks get when the dock is dragged down: the clips
    /// and the space around them.
    static let minimumTracksHeight: CGFloat = 64
    /// Between the rows of one track: a hairline, so they read as one
    /// track and not as tracks of their own.
    static let rowSpacing: CGFloat = 1
}

extension ClosedRange where Bound == TimeInterval {
    /// Whether a block from `start` to `end` is on screen, touching the
    /// edges of the span included.
    func reaches(start: TimeInterval, end: TimeInterval) -> Bool {
        end >= lowerBound && start <= upperBound
    }
}

/// The last rows packed for the text and effects tracks, and what they
/// were packed from. A plain object, so updating it never redraws.
final class StudioRowCache {
    struct Key: Equatable {
        let spans: [StudioLaneSpan]
        let minimumLength: TimeInterval
        let duration: TimeInterval
    }

    struct Entry {
        var key: Key?
        var rows = StudioLaneRows.single
    }

    var text = Entry()
    var effects = Entry()
}

/// The recorded clicks as editor times, and what they were worked out from.
/// A plain object, so updating it never redraws.
final class StudioPressTimeCache {
    struct Key: Equatable {
        let timeline: RecordingClipTimeline
        let count: Int
        let first: TimeInterval?
        let last: TimeInterval?
    }

    var key: Key?
    var times: [TimeInterval] = []
}

/// A row of the timeline, named by its glyph in the gutter.
enum StudioTrack: Hashable, Identifiable {
    case text
    case overlay
    case clips
    case zooms
    case layouts
    /// The narration's words, where each plays.
    case words
    /// An audio lane, 0 at the top.
    case audio(Int)

    var id: String {
        switch self {
        case .text: "text"
        case .overlay: "overlay"
        case .clips: "clips"
        case .zooms: "zooms"
        case .layouts: "layouts"
        case .words: "words"
        case .audio(let lane): "audio\(lane)"
        }
    }

    static let audioHeight: CGFloat = 36

    /// The room under the track. The camera line runs along the film's own
    /// top edge, so the two are one track with nothing between them.
    var gapBelow: CGFloat {
        self == .zooms ? 0 : StudioTimelineMetrics.trackSpacing
    }

    /// The camera line and the film share one ground: its top half and its
    /// bottom half.
    var groundCorners: RectangleCornerRadii {
        let radius = Radius.field
        return switch self {
        case .zooms: RectangleCornerRadii(topLeading: radius, topTrailing: radius)
        case .clips: RectangleCornerRadii(bottomLeading: radius, bottomTrailing: radius)
        default: RectangleCornerRadii(topLeading: radius, bottomLeading: radius, bottomTrailing: radius, topTrailing: radius)
        }
    }

    /// One row's height. Text and effects grow a row for each layer of
    /// blocks that overlap; the dock's `height(of:)` is the whole track.
    var height: CGFloat {
        switch self {
        case .clips: 60
        case .words: StudioWordLane.height
        case .audio: Self.audioHeight
        case .zooms: StudioCameraLineMetrics.height
        case .text, .overlay, .layouts: 30
        }
    }

    var systemImage: String {
        switch self {
        case .text: "character.textbox"
        case .overlay: "square.3.layers.3d"
        case .clips: "video"
        case .zooms: "plus.magnifyingglass"
        case .layouts: "person.crop.rectangle"
        case .words: "text.quote"
        case .audio: "music.note"
        }
    }

    var title: String {
        switch self {
        case .text: "Text"
        case .overlay: "Images and Effects"
        case .clips: "Clips"
        case .zooms: "Camera"
        case .layouts: "Camera Layouts"
        case .words: "Transcript"
        case .audio(let lane): lane == 0 ? "Audio" : "Audio \(lane + 1)"
        }
    }
}

/// Shared horizontal scale for every lane in the Studio timeline. `zoom` is a
/// multiplier over "the whole recording fits the viewport", so zoom 1 keeps
/// the original fixed-width timeline and higher values widen the lanes into a
/// scrolling surface where cuts, trim handles and zoom blocks stay grabbable
/// on long recordings.
struct StudioTimelineScale: Equatable {
    /// Finest scale worth offering; past this a single frame is wider than a
    /// thumbnail tile.
    static let maximumPointsPerSecond: CGFloat = 240
    /// Ceiling on lane width, which is what actually bounds the scale on long
    /// recordings. A 30-minute take still reaches ~55 points per second here.
    static let maximumContentWidth: CGFloat = 100_000

    var viewportWidth: CGFloat
    var duration: TimeInterval
    var zoom: Double

    /// Room before the first moment and after the last, where a selected
    /// block's handles sit when it runs to either end. The tracks' grounds
    /// still run edge to edge; only the time inside them is inset.
    static let edgeInset: CGFloat = 12

    var contentWidth: CGFloat {
        max(viewportWidth, viewportWidth * CGFloat(zoom))
    }

    /// Where the timeline starts and ends across the content.
    var startX: CGFloat { Self.edgeInset }
    var endX: CGFloat { max(startX, contentWidth - Self.edgeInset) }

    var pointsPerSecond: CGFloat {
        duration > 0 ? (endX - startX) / CGFloat(duration) : 0
    }

    var secondsPerPoint: Double {
        pointsPerSecond > 0 ? 1 / Double(pointsPerSecond) : 0
    }

    var isScrollable: Bool {
        contentWidth > viewportWidth + 0.5
    }

    var maxZoom: Double {
        guard duration > 0, viewportWidth > 1 else { return 1 }
        let widest = min(
            Self.maximumContentWidth,
            Self.maximumPointsPerSecond * CGFloat(duration)
        )
        return max(1, Double(widest / viewportWidth))
    }

    func x(for time: TimeInterval) -> CGFloat {
        guard duration > 0, !time.isNaN else { return startX }
        return startX + CGFloat(min(max(time, 0), duration)) * pointsPerSecond
    }

    func time(forX x: CGFloat) -> TimeInterval {
        guard pointsPerSecond > 0, !x.isNaN else { return 0 }
        return min(max(Double((x - startX) / pointsPerSecond), 0), duration)
    }

    /// Editor time span currently on screen, padded a little so lane content
    /// culled against it never pops in at the edges.
    func visibleRange(scrollX: CGFloat) -> ClosedRange<TimeInterval> {
        let margin: CGFloat = 120
        let lower = time(forX: scrollX - margin)
        let upper = time(forX: scrollX + viewportWidth + margin)
        return lower...max(lower, upper)
    }
}

/// The pointer's place over the lanes, in viewport points.
@MainActor
@Observable
final class StudioSkimState {
    var x: CGFloat?
    /// The track the pointer is over, which shows that track's hint.
    var trackID: String?
}

/// The playhead and the skim line, with the only reads of the playhead's
/// time and the pointer's place in the dock. Both change many times a
/// second; kept here, they redraw this layer instead of every lane.
struct StudioPlayheadLayer: View {
    let model: RecordingStudioModel
    let skim: StudioSkimState
    let scale: StudioTimelineScale
    let scrollX: CGFloat
    let skims: Bool
    let isScrubbing: Bool
    /// The playhead moved, so the lanes can scroll to keep it in sight.
    let onMove: (TimeInterval) -> Void

    var body: some View {
        StudioTimelinePlayhead(
            time: model.currentTime,
            scale: scale,
            scrollX: scrollX,
            skimX: skim.x,
            showsSkim: !model.isPlaying && skims && !model.isDraggingTimelineBlock && !model.isTrimmingClip,
            isScrubbing: isScrubbing
        ) { time in
            model.pause()
            model.seek(to: time)
        }
        .transaction { $0.animation = nil }
        .onChange(of: model.currentTime) { _, time in onMove(time) }
    }
}

/// Full-height playhead drawn as one pin: a soft rounded head above the
/// ruler whose underside flows into the stem through concave fillets. At
/// rest the head is a small tab; hovered or dragged it widens into a
/// readout of the time, then folds back. The head is the only hit target -
/// everywhere else the overlay passes clicks through to the tracks
/// underneath. The pointer's skim line is drawn here too, so it runs
/// through every lane rather than just the clip strip.
private struct StudioTimelinePlayhead: View {
    let time: TimeInterval
    let scale: StudioTimelineScale
    let scrollX: CGFloat
    /// The pointer's position while skimming, in viewport points.
    let skimX: CGFloat?
    let showsSkim: Bool
    /// The playhead is being scrubbed from the ruler, the clips or an empty
    /// track; the head opens into its readout as if it were dragged.
    var isScrubbing = false
    let onScrub: (TimeInterval) -> Void

    @State private var isHovering = false
    /// A gesture state, so a drag the system cancels still lets go.
    @GestureState private var isDragging = false

    private enum Metrics {
        static let headSize = CGSize(width: 17, height: 12)
        static let readoutSize = CGSize(width: 56, height: 17)
        static let hitSize = CGSize(width: 28, height: StudioTimelineMetrics.playheadLaneHeight + 4)
    }

    private static let coordinateSpace = "studio.playheadLane"

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let laneHeight = StudioTimelineMetrics.playheadLaneHeight
            // Viewport space: the playhead overlay never scrolls, it just
            // tracks the scrolled lanes underneath it.
            let x = scale.x(for: time) - scrollX
            let isVisible = x >= -2 && x <= width + 2
            let isExpanded = isHovering || isDragging || isScrubbing
            let head = isExpanded ? Metrics.readoutSize : Metrics.headSize
            // The stem stays on the true time. At the start the head
            // overhangs the track gutter; at the end the inspector column
            // would clip it, so it stops at the edge and the stem slides
            // across to its trailing side.
            let headX = min(x, width - head.width / 2)
            // The head hangs from the top of its lane, so the readout grows
            // downward toward the ruler rather than off the dock.
            let headTop = laneHeight - Metrics.headSize.height - 1

            ZStack(alignment: .topLeading) {
                if showsSkim, let skimX, !isDragging, !isScrubbing {
                    Rectangle()
                        .fill(Color.primary.opacity(0.32))
                        .frame(width: 1, height: max(0, proxy.size.height - laneHeight))
                        .offset(x: skimX - 0.5, y: laneHeight)
                        .allowsHitTesting(false)
                }

                PlayheadPinShape(
                    headHeight: head.height,
                    stemOffset: x - headX
                )
                .fill(Palette.highlight)
                .shadow(color: .black.opacity(0.28), radius: 1.5, y: 0.5)
                .overlay {
                    if isExpanded {
                        Text(studioPreciseTimecode(time))
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .fixedSize()
                            .frame(width: head.width, height: head.height)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .transition(AnyTransition(.blurReplace))
                    }
                }
                .frame(width: head.width, height: max(0, proxy.size.height - headTop))
                .offset(x: headX - head.width / 2, y: headTop)
                .allowsHitTesting(false)
                .opacity(isVisible ? 1 : 0)

                Color.clear
                    .frame(width: max(Metrics.hitSize.width, head.width), height: Metrics.hitSize.height)
                    .contentShape(Rectangle())
                    .onHover { isHovering = $0 }
                    .pointerStyle(.columnResize)
                    .gesture(
                        DragGesture(
                            minimumDistance: 0,
                            coordinateSpace: .named(Self.coordinateSpace)
                        )
                        .updating($isDragging) { _, isDragging, _ in isDragging = true }
                        .onChanged { value in
                            onScrub(scale.time(forX: value.location.x + scrollX))
                        }
                    )
                    .position(x: headX, y: Metrics.hitSize.height / 2 - 2)
                    .allowsHitTesting(isVisible)
            }
        }
        .coordinateSpace(name: Self.coordinateSpace)
        // Opening into the readout and folding back is the one spring left
        // on the timeline.
        .motion(.morphQuick, value: isHovering || isDragging || isScrubbing)
    }
}

/// A playhead pin in one outline: a rounded head across the top of the
/// rect, a stem down to the bottom, and concave fillets where the head's
/// underside meets the stem so the two read as a single soft piece. The
/// stem can sit right of centre, up to the head's trailing edge; as it gets
/// there that side's corners close up, so the pin becomes a flag.
private struct PlayheadPinShape: Shape {
    var headHeight: CGFloat
    var stemOffset: CGFloat = 0
    var stemWidth: CGFloat = 2
    var cornerRadius: CGFloat = 4
    var filletRadius: CGFloat = 3.5

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(headHeight, stemOffset) }
        set {
            headHeight = newValue.first
            stemOffset = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let head = min(headHeight, rect.height)
        let corner = min(cornerRadius, head / 2, rect.width / 2)
        let halfStem = stemWidth / 2
        let stemX = min(
            max(rect.midX + stemOffset, rect.minX + corner + halfStem),
            rect.maxX - halfStem
        )
        // Head left between the stem and the trailing edge. The trailing
        // corners shrink with it, reaching square when the stem is flush.
        let trailingRoom = rect.maxX - (stemX + halfStem)
        let trailingCorner = min(corner, trailingRoom)
        // A fillet can't reach past the head's own rounded corners.
        let leadingFillet = max(0, min(
            filletRadius,
            stemX - halfStem - (rect.minX + corner),
            rect.height - head
        ))
        let trailingFillet = max(0, min(
            filletRadius,
            trailingRoom - trailingCorner,
            rect.height - head
        ))
        let headBottom = rect.minY + head

        var path = Path()
        path.move(to: CGPoint(x: rect.minX + corner, y: rect.minY))
        // Under a point of room the lip would read as a notch, so the
        // pin is already a flag.
        if trailingRoom > 1 {
            path.addArc(
                tangent1End: CGPoint(x: rect.maxX, y: rect.minY),
                tangent2End: CGPoint(x: rect.maxX, y: headBottom),
                radius: trailingCorner
            )
            path.addArc(
                tangent1End: CGPoint(x: rect.maxX, y: headBottom),
                tangent2End: CGPoint(x: stemX + halfStem, y: headBottom),
                radius: trailingCorner
            )
            // Underside into the stem's right edge, curving down.
            path.addArc(
                tangent1End: CGPoint(x: stemX + halfStem, y: headBottom),
                tangent2End: CGPoint(x: stemX + halfStem, y: rect.maxY),
                radius: trailingFillet
            )
        } else {
            // Flush: the top edge turns straight down into the stem.
            path.addLine(to: CGPoint(x: stemX + halfStem, y: rect.minY))
        }
        path.addLine(to: CGPoint(x: stemX + halfStem, y: rect.maxY))
        path.addLine(to: CGPoint(x: stemX - halfStem, y: rect.maxY))
        // Back up the stem's left edge and out along the underside.
        path.addArc(
            tangent1End: CGPoint(x: stemX - halfStem, y: headBottom),
            tangent2End: CGPoint(x: rect.minX, y: headBottom),
            radius: leadingFillet
        )
        path.addArc(
            tangent1End: CGPoint(x: rect.minX, y: headBottom),
            tangent2End: CGPoint(x: rect.minX, y: rect.minY),
            radius: corner
        )
        path.addArc(
            tangent1End: CGPoint(x: rect.minX, y: rect.minY),
            tangent2End: CGPoint(x: rect.maxX, y: rect.minY),
            radius: corner
        )
        path.closeSubpath()
        return path
    }
}

/// Absolute-time ruler above the tracks, drawn like the web editor's: each
/// major tick is a hairline the full height of the ruler with its time just
/// after it, minor ticks stand along the floor, and a hairline closes the
/// ruler off from the tracks. The ruler itself never scrolls: it draws only
/// the time span currently on screen, so a deeply zoomed timeline costs the
/// same to render as a fitted one.
struct StudioTimelineRuler: View {
    let duration: Double
    let pointsPerSecond: CGFloat
    let scrollX: CGFloat
    /// The stretch marked with I and O, drawn as a band.
    var range: ClosedRange<TimeInterval>?
    /// Editor times of markers, drawn as small flags.
    var markers: [TimeInterval] = []

    private static let minorTickHeight: CGFloat = 5
    private static let labelInset = CGPoint(x: 5, y: 2)

    var body: some View {
        Canvas { context, size in
            context.fill(
                Path(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)),
                with: .color(Palette.hairline)
            )
            guard duration > 0.2, pointsPerSecond > 0, size.width > 60 else { return }

            if let range {
                let low = CGFloat(range.lowerBound) * pointsPerSecond - scrollX
                let high = CGFloat(range.upperBound) * pointsPerSecond - scrollX
                let band = CGRect(x: low, y: 0, width: max(1, high - low), height: size.height)
                context.fill(Path(band), with: .color(Color(nsColor: .systemYellow).opacity(0.28)))
                for edge in [low, high] {
                    context.fill(Path(CGRect(x: edge - 1, y: 0, width: 2, height: size.height)),
                                 with: .color(Color(nsColor: .systemYellow)))
                }
            }

            let step = Self.labelStep(forPointsPerSecond: pointsPerSecond)
            let minorStep = Self.minorStep(for: step)
            let startTime = max(0, Double(scrollX / pointsPerSecond))
            let endTime = min(duration, Double((scrollX + size.width) / pointsPerSecond))

            func x(for time: Double) -> CGFloat {
                CGFloat(time) * pointsPerSecond - scrollX
            }

            // Minor ticks first, so a major line covers the one it lands on.
            var minorIndex = max(0, Int(floor(startTime / minorStep)))
            while true {
                let time = Double(minorIndex) * minorStep
                minorIndex += 1
                guard time <= endTime else { break }
                context.fill(
                    Path(CGRect(
                        x: x(for: time) - 0.5,
                        y: size.height - 1 - Self.minorTickHeight,
                        width: 1,
                        height: Self.minorTickHeight
                    )),
                    with: .color(.primary.opacity(0.14))
                )
            }

            var index = max(0, Int(floor(startTime / step)))
            let lastIndex = Int(ceil(endTime / step))
            while index <= lastIndex {
                let time = Double(index) * step
                index += 1
                guard time <= duration else { break }
                let tickX = x(for: time)
                context.fill(
                    Path(CGRect(x: tickX - 0.5, y: 0, width: 1, height: size.height)),
                    with: .color(Palette.hairline)
                )

                // The start needs no label: the playhead's head parks over
                // it, and the gutter already says where the cut begins.
                guard time > 0 else { continue }

                // The same face as the transport's readouts, so the ruler
                // and the times above it read as one family.
                let label = context.resolve(
                    Text(Self.label(for: time, step: step))
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(Palette.tertiaryLabel)
                )
                let labelSize = label.measure(in: size)
                let labelX = tickX + Self.labelInset.x
                // A label that would run off the trailing edge is left out
                // rather than squeezed against the tick before it.
                guard labelX + labelSize.width <= size.width else { continue }
                context.draw(label, in: CGRect(
                    x: labelX,
                    y: Self.labelInset.y,
                    width: labelSize.width,
                    height: labelSize.height
                ))
            }

            // Markers: a small flag hanging from the top of the ruler.
            for time in markers {
                let markerX = CGFloat(time) * pointsPerSecond - scrollX
                guard markerX >= -6, markerX <= size.width + 6 else { continue }
                var flag = Path()
                flag.move(to: CGPoint(x: markerX - 4, y: 0))
                flag.addLine(to: CGPoint(x: markerX + 4, y: 0))
                flag.addLine(to: CGPoint(x: markerX + 4, y: 6))
                flag.addLine(to: CGPoint(x: markerX, y: 10))
                flag.addLine(to: CGPoint(x: markerX - 4, y: 6))
                flag.closeSubpath()
                context.fill(flag, with: .color(Color(nsColor: .systemOrange)))
            }
        }
    }

    /// Smallest "nice" interval whose labels stay comfortably apart at the
    /// current scale. Sub-second steps unlock once a zoomed lane spreads a
    /// single second across most of the viewport.
    private static func labelStep(forPointsPerSecond pointsPerSecond: CGFloat) -> Double {
        let candidates: [Double] = [
            0.1, 0.2, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 1800
        ]
        for candidate in candidates where CGFloat(candidate) * pointsPerSecond >= 72 {
            return candidate
        }
        return candidates.last ?? 60
    }

    /// Fifths of a step that divides into them evenly, quarters otherwise.
    private static func minorStep(for step: Double) -> Double {
        let isFifths = step >= 1 && step.truncatingRemainder(dividingBy: 5) == 0
        return step / (isFifths ? 5 : 4)
    }

    private static func label(for time: Double, step: Double) -> String {
        step < 1 ? studioPreciseTimecode(time) : studioTimecode(time)
    }
}

// The Studio writes every time one of two ways: `m:ss` for positions and
// lengths on the ruler, blocks, clips and window title, and `m:ss.f` for the
// playhead readouts. No leading zero on the minutes, `h:mm:ss` past an hour.

/// A position on the timeline, `m:ss`, rounded down so a label never runs
/// ahead of the frame it marks.
func studioTimecode(_ seconds: Double) -> String {
    studioClockText(wholeSeconds: Int(studioSafeSeconds(seconds).rounded(.down)))
}

/// A length, `m:ss`, rounded to the nearest second.
func studioClock(_ seconds: Double) -> String {
    studioClockText(wholeSeconds: Int(studioSafeSeconds(seconds).rounded()))
}

/// The playhead's time, `m:ss.f`. Counted in tenths so 59.96 reads 1:00.0,
/// never 0:60.0.
func studioPreciseTimecode(_ seconds: Double) -> String {
    let tenths = Int((studioSafeSeconds(seconds) * 10).rounded(.down))
    return "\(studioClockText(wholeSeconds: tenths / 10)).\(tenths % 10)"
}

private func studioSafeSeconds(_ seconds: Double) -> Double {
    max(0, seconds.isFinite ? seconds : 0)
}

private func studioClockText(wholeSeconds total: Int) -> String {
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    let remainingSeconds = total % 60
    return hours > 0
        ? String(format: "%d:%02d:%02d", hours, minutes, remainingSeconds)
        : String(format: "%d:%02d", minutes, remainingSeconds)
}

/// Files dragged over the tracks: the tracks their kinds land on, and the
/// moment under the pointer.
struct StudioMediaDrop: Equatable {
    var tracks: Set<StudioTrack>
    var time: TimeInterval
}

/// Takes files from Finder. Images and GIFs land on the overlay track and
/// audio on the audio track; when a drag doesn't say what it carries, both
/// light up.
struct StudioMediaDropDelegate: DropDelegate {
    let canDrop: Bool
    let time: (CGPoint) -> TimeInterval
    let onPreview: (StudioMediaDrop?) -> Void
    let onDrop: ([URL], TimeInterval) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        canDrop && info.hasItemsConforming(to: [.fileURL])
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard validateDrop(info: info) else {
            onPreview(nil)
            return DropProposal(operation: .forbidden)
        }
        var tracks: Set<StudioTrack> = []
        if info.hasItemsConforming(to: [.image]) { tracks.insert(.overlay) }
        if info.hasItemsConforming(to: [.audio]) { tracks.insert(.audio(0)) }
        if tracks.isEmpty { tracks = [.overlay, .audio(0)] }
        onPreview(StudioMediaDrop(tracks: tracks, time: time(info.location)))
        return DropProposal(operation: .copy)
    }

    func dropExited(info: DropInfo) {
        onPreview(nil)
    }

    func performDrop(info: DropInfo) -> Bool {
        onPreview(nil)
        guard canDrop else { return false }
        let at = time(info.location)
        let providers = info.itemProviders(for: [.fileURL])
        Task { @MainActor in
            var urls: [URL] = []
            for provider in providers {
                let url: URL? = await withCheckedContinuation { continuation in
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        continuation.resume(returning: url)
                    }
                }
                if let url { urls.append(url) }
            }
            if !urls.isEmpty { onDrop(urls, at) }
        }
        return true
    }
}

// MARK: - Layout lane

/// Camera layout cues. Dragging across empty track draws out a layout in
/// the gap it started in; a click scrubs, as on the zoom track.
struct StudioLayoutLane: View {
    @Bindable var model: RecordingStudioModel
    let scale: StudioTimelineScale
    let visibleRange: ClosedRange<TimeInterval>

    var body: some View {
        let blocks = model.cameraLayoutTimelineBlocks
        StudioBlockLane(
            model: model,
            blocks: visibleBlocks(of: blocks),
            selectedID: model.selectedLayoutCueID,
            scale: scale,
            height: StudioTrack.layouts.height,
            overlap: .forbidden(spans: blocks.map {
                StudioLaneSpan(id: $0.id, editorStart: $0.editorStart, editorEnd: $0.editorEnd)
            }),
            empty: .create(tint: Palette.layoutCue, minimumLength: RecordingCameraLayoutCue.minimumDuration) { range in
                model.addLayoutCue(overEditorRange: range)
            },
            actions: StudioBlockLaneActions(
                select: { model.selectLayoutCue(id: $0.id) },
                begin: { _ in model.beginLayoutCueEdit() },
                edit: apply,
                end: { kind in model.endLayoutCueEdit(actionName: kind == .move ? "Move Layout" : "Resize Layout") }
            ),
            content: { block, state in content(for: block, state: state) },
            menu: { block in menu(for: block.item) },
            help: { block in
                "\(block.item.layout.detailedTitle). Drag to move, drag an end to resize, right-click to change."
            }
        )
        .opacity(model.showsCameraLayer ? 1 : 0.45)
        .contextMenu {
            Menu("Add Layout at Playhead") {
                ForEach(RecordingCameraLayout.presets, id: \.self) { preset in
                    Button(preset.detailedTitle, systemImage: preset.systemImage) {
                        model.addLayoutCue(
                            at: model.currentTime,
                            layout: model.style.camera.layout.adopting(preset)
                        )
                    }
                }
            }
        }
    }

    private func content(
        for block: StudioLaneBlock<RecordingCameraLayoutCue>,
        state: StudioBlockState
    ) -> some View {
        let rampWidth = min(
            state.width / 2,
            CGFloat(RecordingCameraLayoutTimeline.transitionDuration) * scale.pointsPerSecond
        )
        return StudioBlockLabel(
            systemImage: block.item.layout.systemImage,
            title: block.item.layout.title,
            detail: studioTimecode(block.editorLength),
            state: state,
            color: StudioBlockStyle.layout.onTint
        )
        .background {
            StudioBlockSurface(fill: StudioBlockStyle.layout.fill(isHovering: state.isHovered))
                .overlay(alignment: .leading) {
                    // Where the layout is still morphing in.
                    Rectangle()
                        .fill(StudioBlockStyle.layout.onTint.opacity(0.16))
                        .frame(width: rampWidth)
                    .studioBlockClip()
                }
        }
    }

    private func apply(_ edit: StudioBlockEdit<RecordingCameraLayoutCue>) {
        let base = edit.base
        var cue = base.item
        let minimum = RecordingCameraLayoutCue.minimumDuration
        switch edit.kind {
        case .move:
            let range = studioMovedSourceRange(
                model: model,
                editorStart: base.editorStart + edit.delta,
                editorLength: base.editorLength
            )
            cue.start = range.start
            cue.end = range.end
            model.moveLayoutCue(cue)
        case .trimLeading:
            let source = model.sourceTime(atEditorTime: base.editorStart + edit.delta)
            cue.start = min(max(0, source), base.item.end - minimum)
            model.resizeLayoutCue(cue)
        case .trimTrailing:
            let source = model.sourceTime(atEditorTime: base.editorEnd + edit.delta)
            cue.end = max(base.item.start + minimum, min(model.sourceDuration, source))
            model.resizeLayoutCue(cue)
        }
    }

    @ViewBuilder
    private func menu(for cue: RecordingCameraLayoutCue) -> some View {
        Menu("Layout") {
            ForEach(RecordingCameraLayout.presets, id: \.self) { preset in
                Toggle(
                    preset.detailedTitle,
                    isOn: Binding(
                        get: { cue.layout.matches(preset: preset) },
                        set: { _ in
                            var updated = cue
                            updated.layout = cue.layout.adopting(preset)
                            model.updateLayoutCue(updated, actionName: "Change Layout")
                        }
                    )
                )
            }
        }

        Divider()

        Button("Remove Layout", systemImage: "trash", role: .destructive) {
            model.removeLayoutCue(id: cue.id)
        }
    }

    private func visibleBlocks(of blocks: [RecordingCameraLayoutTimelineBlock]) -> [StudioLaneBlock<RecordingCameraLayoutCue>] {
        blocks
            .filter { visibleRange.reaches(start: $0.editorStart, end: $0.editorEnd) }
            .map { StudioLaneBlock(item: $0.cue, editorStart: $0.editorStart, editorEnd: $0.editorEnd) }
    }
}

// MARK: - Text and pixelate tracks

/// One row of text blocks. Dragging across empty track adds a text over the
/// dragged range; a click scrubs. Texts may overlap in time: each sits on
/// the first row with room for it, or, with the track tucked, overlapping
/// texts run into one stack that opens the track when clicked.
struct StudioTextLane: View {
    @Bindable var model: RecordingStudioModel
    let scale: StudioTimelineScale
    let visibleRange: ClosedRange<TimeInterval>
    /// Overlapping texts are spread over rows; this lane draws one of them.
    let rows: StudioLaneRows
    let row: Int
    /// The track is folded to one row, overlapping texts shown as stacks.
    var isTucked = false
    var onExpand: () -> Void = {}
    let onScrubbing: (Bool) -> Void

    var body: some View {
        StudioBlockLane(
            model: model,
            blocks: visibleBlocks,
            selectedID: model.selectedTextID,
            scale: scale,
            height: StudioTrack.text.height,
            empty: .create(tint: Palette.textCue, minimumLength: RecordingTextOverlay.minimumDuration) { range in
                model.addText(fromEditorTime: range.lowerBound, toEditorTime: range.upperBound)
            },
            onScrubbing: onScrubbing,
            actions: StudioBlockLaneActions(
                select: { item in
                    switch item {
                    case .text(let text): model.selectText(id: text.id)
                    case .stack: onExpand()
                    }
                },
                begin: { _ in model.beginTextEdit() },
                edit: { edit in
                    guard case .text(var text) = edit.base.item else { return }
                    let range = studioOverlaySourceRange(for: edit, model: model, start: text.start, end: text.end)
                    text.start = range.start
                    text.end = range.end
                    model.setText(text)
                },
                end: { kind in model.endTextEdit(actionName: kind == .move ? "Move Text" : "Resize Text") }
            ),
            content: { block, state in
                switch block.item {
                case .text(let text):
                    StudioOverlayBlockContent(
                        style: .text,
                        systemImage: "textformat",
                        title: title(for: text),
                        length: block.editorLength,
                        state: state
                    )
                case .stack(let stack):
                    StudioOverlayBlockContent(
                        style: .text,
                        systemImage: StudioStackedItem.systemImage,
                        title: "\(stack.memberIDs.count) Texts",
                        length: block.editorLength,
                        state: state
                    )
                }
            },
            menu: { block in
                switch block.item {
                case .text(let text):
                    Button("Delete Text", systemImage: "trash", role: .destructive) {
                        model.removeText(id: text.id)
                    }
                case .stack:
                    Button("Show All Texts", systemImage: "rectangle.expand.vertical", action: onExpand)
                }
            },
            help: { block in
                switch block.item {
                case .text(let text):
                    "\(title(for: text)). Drag to move, drag an end to resize, right-click for options."
                case .stack(let stack):
                    "\(stack.memberIDs.count) texts overlap here. Click to show them all."
                }
            },
            isFixed: { $0.isStack }
        )
        .contextMenu {
            Button("Add Text at Playhead", systemImage: "textformat") {
                model.addText(atEditorTime: model.currentTime)
            }
        }
    }

    private func title(for text: RecordingTextOverlay) -> String {
        text.text.isEmpty ? "Text" : text.text.replacingOccurrences(of: "\n", with: " ")
    }

    private var visibleBlocks: [StudioLaneBlock<StudioTextItem>] {
        let texts = model.textTimelineBlocks
            .filter { isTucked ? rows.stack(containing: $0.item.id) == nil : rows.row(of: $0.item.id) == row }
            .map { StudioLaneBlock(item: StudioTextItem.text($0.item), editorStart: $0.editorStart, editorEnd: $0.editorEnd) }
        let stacks: [StudioLaneBlock<StudioTextItem>] = isTucked
            ? rows.stacks.map { StudioLaneBlock(item: StudioTextItem.stack($0), editorStart: $0.editorStart, editorEnd: $0.editorEnd) }
            : []
        return (texts + stacks).filter {
            visibleRange.reaches(start: $0.editorStart, end: $0.editorEnd)
        }
    }
}

/// What sits on the Text track: a text, or, tucked, a stack of them.
private enum StudioTextItem: Identifiable {
    case text(RecordingTextOverlay)
    case stack(StudioLaneRows.Stack)

    var id: UUID {
        switch self {
        case .text(let text): text.id
        case .stack(let stack): stack.id
        }
    }

    var isStack: Bool {
        if case .stack = self { true } else { false }
    }
}

/// How a tucked stack of blocks names itself.
private enum StudioStackedItem {
    static let systemImage = "square.stack"
}

/// What sits on the Images and Effects track. Images and pixelate or blur
/// regions share it, so they hit-test together. Tucked, overlapping ones
/// run into a stack.
private enum StudioEffectsItem: Identifiable {
    case image(RecordingImageOverlay)
    case redaction(RecordingRedaction)
    case stack(StudioLaneRows.Stack, title: String, isEffectsOnly: Bool)

    var id: UUID {
        switch self {
        case .image(let overlay): overlay.id
        case .redaction(let redaction): redaction.id
        case .stack(let stack, _, _): stack.id
        }
    }

    var title: String {
        switch self {
        case .image(let overlay): overlay.isAnimated ? "\(overlay.displayName) · GIF" : overlay.displayName
        case .redaction(let redaction): redaction.style.title
        case .stack(_, let title, _): title
        }
    }

    var isStack: Bool {
        if case .stack = self { true } else { false }
    }
}

/// One row of images, GIFs, and pixelate and blur blocks, on the Images and
/// Effects track. Blocks that overlap in time sit on rows of their own, or,
/// with the track tucked, run into one stack that opens the track when
/// clicked. A drag across empty track scrubs.
struct StudioRedactionLane: View {
    @Bindable var model: RecordingStudioModel
    let scale: StudioTimelineScale
    let visibleRange: ClosedRange<TimeInterval>
    /// Overlapping images and effects are spread over rows; this lane draws
    /// one of them.
    let rows: StudioLaneRows
    let row: Int
    /// The track is folded to one row, overlapping blocks shown as stacks.
    var isTucked = false
    var onExpand: () -> Void = {}
    let onScrubbing: (Bool) -> Void

    var body: some View {
        StudioBlockLane(
            model: model,
            blocks: visibleBlocks,
            selectedID: model.selectedImageID ?? model.selectedRedactionID,
            scale: scale,
            height: StudioTrack.overlay.height,
            empty: .scrub,
            onScrubbing: onScrubbing,
            actions: StudioBlockLaneActions(
                select: { item in
                    switch item {
                    case .image(let overlay): model.selectImage(id: overlay.id)
                    case .redaction(let redaction): model.selectRedaction(id: redaction.id)
                    case .stack: onExpand()
                    }
                },
                begin: { _ in
                    model.beginImageEdit()
                    model.beginRedactionEdit()
                },
                edit: apply,
                end: { kind in
                    let verb = kind == .move ? "Move" : "Resize"
                    model.endImageEdit(actionName: "\(verb) Image")
                    model.endRedactionEdit(actionName: "\(verb) Pixelate")
                }
            ),
            content: { block, state in
                switch block.item {
                case .image(let overlay):
                    StudioOverlayBlockContent(
                        style: .image,
                        systemImage: overlay.isAnimated ? "photo.stack" : "photo",
                        title: block.item.title,
                        length: block.editorLength,
                        state: state
                    )
                case .redaction(let redaction):
                    // Effects carry light stripes, so they read apart from
                    // images.
                    StudioOverlayBlockContent(
                        style: .effect,
                        systemImage: redaction.style.systemImage,
                        title: block.item.title,
                        length: block.editorLength,
                        state: state,
                        isHatched: true
                    )
                case .stack(_, let title, let isEffectsOnly):
                    StudioOverlayBlockContent(
                        style: isEffectsOnly ? .effect : .image,
                        systemImage: StudioStackedItem.systemImage,
                        title: title,
                        length: block.editorLength,
                        state: state,
                        isHatched: isEffectsOnly
                    )
                }
            },
            menu: { block in menu(for: block.item) },
            help: { block in
                switch block.item {
                case .stack(let stack, _, _):
                    "\(stack.memberIDs.count) overlap here. Click to show them all."
                default:
                    "\(block.item.title). Drag to move, drag an end to resize, right-click for options."
                }
            },
            isFixed: { $0.isStack }
        )
        .contextMenu {
            Button("Pixelate at Playhead", systemImage: "squareshape.split.3x3") {
                model.addRedaction(atEditorTime: model.currentTime)
            }
            Button("Blur at Playhead", systemImage: "drop.halffull") {
                model.addRedaction(atEditorTime: model.currentTime, style: .blur)
            }
        }
    }

    private func apply(_ edit: StudioBlockEdit<StudioEffectsItem>) {
        switch edit.base.item {
        case .image(var overlay):
            let range = studioOverlaySourceRange(for: edit, model: model, start: overlay.start, end: overlay.end)
            overlay.start = range.start
            overlay.end = range.end
            model.setImage(overlay)
        case .redaction(var redaction):
            let range = studioOverlaySourceRange(for: edit, model: model, start: redaction.start, end: redaction.end)
            redaction.start = range.start
            redaction.end = range.end
            model.setRedaction(redaction)
        case .stack:
            break
        }
    }

    @ViewBuilder
    private func menu(for item: StudioEffectsItem) -> some View {
        switch item {
        case .image(let overlay):
            Button("Delete Image", systemImage: "trash", role: .destructive) {
                model.removeImage(id: overlay.id)
            }
        case .redaction(let redaction):
            Menu("Style") {
                ForEach(RecordingRedaction.Style.allCases) { style in
                    Toggle(style.title, isOn: Binding(
                        get: { redaction.style == style },
                        set: { _ in
                            var edited = redaction
                            edited.style = style
                            model.updateRedaction(edited, actionName: "Change Pixelate Style")
                        }
                    ))
                }
            }
            Divider()
            Button("Delete \(redaction.style.title)", systemImage: "trash", role: .destructive) {
                model.removeRedaction(id: redaction.id)
            }
        case .stack:
            Button("Show All", systemImage: "rectangle.expand.vertical", action: onExpand)
        }
    }

    /// Images under effects, as they draw on the video.
    private var visibleBlocks: [StudioLaneBlock<StudioEffectsItem>] {
        let images = model.imageTimelineBlocks.map {
            StudioLaneBlock(item: StudioEffectsItem.image($0.item), editorStart: $0.editorStart, editorEnd: $0.editorEnd)
        }
        let redactions = model.redactionTimelineBlocks.map {
            StudioLaneBlock(item: StudioEffectsItem.redaction($0.item), editorStart: $0.editorStart, editorEnd: $0.editorEnd)
        }
        let blocks = (images + redactions).filter {
            isTucked ? rows.stack(containing: $0.id) == nil : rows.row(of: $0.id) == row
        }
        let stacks: [StudioLaneBlock<StudioEffectsItem>] = isTucked ? rows.stacks.map { stack in
            let summary = summary(of: stack)
            return StudioLaneBlock(
                item: StudioEffectsItem.stack(stack, title: summary.title, isEffectsOnly: summary.isEffectsOnly),
                editorStart: stack.editorStart,
                editorEnd: stack.editorEnd
            )
        } : []
        return (blocks + stacks).filter {
            visibleRange.reaches(start: $0.editorStart, end: $0.editorEnd)
        }
    }

    /// "4 Pixelates" when a stack is all one kind, "4 Effects" for pixelate
    /// and blur together, "4 Items" with images among them.
    private func summary(of stack: StudioLaneRows.Stack) -> (title: String, isEffectsOnly: Bool) {
        let members = Set(stack.memberIDs)
        let styles = Set(model.redactions.filter { members.contains($0.id) }.map(\.style))
        let imageCount = model.imageOverlays.filter { members.contains($0.id) }.count
        let count = stack.memberIDs.count
        if imageCount == count { return ("\(count) Images", false) }
        if imageCount > 0 { return ("\(count) Items", false) }
        if styles.count == 1, let style = styles.first { return ("\(count) \(style.title)s", true) }
        return ("\(count) Effects", true)
    }
}

/// Where a text, image or effect lands after a drag. A move keeps its
/// length on the timeline; a trim moves one end, never past the other.
private func studioOverlaySourceRange<Item>(
    for edit: StudioBlockEdit<Item>,
    model: RecordingStudioModel,
    start: TimeInterval,
    end: TimeInterval
) -> (start: TimeInterval, end: TimeInterval) {
    switch edit.kind {
    case .move:
        return studioMovedSourceRange(
            model: model,
            editorStart: edit.base.editorStart + edit.delta,
            editorLength: edit.base.editorLength
        )
    case .trimLeading:
        let source = model.sourceTime(atEditorTime: edit.base.editorStart + edit.delta)
        return (min(source, end - 0.1), end)
    case .trimTrailing:
        let source = model.sourceTime(atEditorTime: edit.base.editorEnd + edit.delta)
        return (start, max(source, start + 0.1))
    }
}

/// A text, image or effect block: its surface, stripes for effects, and
/// its label.
private struct StudioOverlayBlockContent: View {
    let style: StudioBlockStyle
    let systemImage: String
    let title: String
    let length: TimeInterval
    let state: StudioBlockState
    var isHatched = false

    var body: some View {
        StudioBlockLabel(
            systemImage: systemImage,
            title: title,
            detail: studioTimecode(length),
            state: state,
            color: style.onTint
        )
        .background {
            StudioBlockSurface(fill: style.fill(isHovering: state.isHovered))
                .overlay {
                    if isHatched {
                        StudioBlockHatch(color: style.onTint.opacity(0.1), spacing: 12, lineWidth: 6)
                    }
                }
        }
    }
}

// MARK: - Audio lanes

/// One lane of sound under the video. Blocks sit on the edited video's
/// clock: the body moves a clip along the video (and up or down to another
/// lane), its ends trim the file. ⇧- or ⌘-click adds clips to the
/// selection, and a drag moves all of them. A linked clip wears a link
/// mark and is cut with the video above it. A drag across empty lane
/// scrubs.
struct StudioAudioLane: View {
    @Bindable var model: RecordingStudioModel
    let lane: Int
    let snaps: Bool
    let scale: StudioTimelineScale
    let visibleRange: ClosedRange<TimeInterval>
    let onScrubbing: (Bool) -> Void
    /// While an edge is caught on a snap point, that point.
    let onSnapGuide: (TimeInterval?) -> Void
    /// The moments an edit in progress catches on, gathered once when it
    /// starts: nothing they come from changes while a clip is dragged, and a
    /// drag asks for them on every tick.
    @State private var snapCache = StudioSnapPointCache()

    /// How near, in points, an edge has to come to a snap point to catch.
    private static let snapDistance: CGFloat = 7
    /// One lane's height with the gap after it, for dragging between lanes.
    private static let laneStride = StudioTrack.audioHeight + StudioTimelineMetrics.trackSpacing

    var body: some View {
        StudioBlockLane(
            model: model,
            blocks: visibleBlocks,
            selectedID: model.selectedAudioClipID,
            scale: scale,
            height: StudioTrack.audioHeight,
            empty: .scrub,
            onScrubbing: onScrubbing,
            actions: StudioBlockLaneActions(
                select: select,
                begin: { kind in
                    snapCache.points = nil
                    model.beginAudioClipEdit()
                    if kind == .move { model.isMovingAudioClip = true }
                },
                edit: apply,
                end: { kind in
                    snapCache.points = nil
                    model.isMovingAudioClip = false
                    onSnapGuide(nil)
                    model.endAudioClipEdit(actionName: kind == .move ? "Move Audio" : "Trim Audio")
                }
            ),
            content: { block, state in content(for: block.item, state: state) },
            menu: { block in menu(for: block.item) },
            help: { block in
                block.item.start + block.item.duration > model.duration + 0.01
                    ? "\(block.item.displayName). Continues past the end of the video."
                    : "\(block.item.displayName). Drag to move, drag an end to trim, ⇧-click to select more, right-click for more."
            }
        )
    }

    private func select(_ clip: RecordingAudioClip) {
        let modifiers = NSEvent.modifierFlags
        if modifiers.contains(.shift) || modifiers.contains(.command) {
            model.toggleAudioClipInSelection(id: clip.id)
        } else if model.selectedAudioClipIDs.contains(clip.id), model.selectedAudioClipIDs.count > 1 {
            // Pressing a clip that is part of a selection keeps the rest, so
            // the whole selection can be dragged.
            model.selectedAudioClipID = clip.id
        } else {
            model.selectAudioClip(id: clip.id)
        }
    }

    @ViewBuilder
    private func menu(for clip: RecordingAudioClip) -> some View {
        StudioAudioSplitMenuItem(model: model, clip: clip)
        Button("Duplicate", systemImage: "plus.square.on.square") {
            model.duplicateAudioClip(id: clip.id)
        }
        Divider()
        Button(clip.isMuted ? "Unmute" : "Mute", systemImage: clip.isMuted ? "speaker.wave.2" : "speaker.slash") {
            model.toggleAudioClipMuted(id: clip.id)
        }
        Button(
            clip.isLinked ? "Unlink from Video" : "Link to Video",
            systemImage: "link"
        ) {
            model.setAudioClipLinked(!clip.isLinked, id: clip.id)
        }
        if !clip.isLinked {
            Menu("Speed", systemImage: "hare") {
                ForEach(RecordingAudioClip.speedPresets, id: \.self) { speed in
                    Toggle(
                        speed == 1 ? "Normal (1×)" : RecordingClipSegment.speedTitle(speed),
                        isOn: Binding(
                            get: { abs(clip.speed - speed) < 0.001 },
                            set: { _ in model.setAudioClipSpeed(speed, id: clip.id) }
                        )
                    )
                }
            }
        }
        Divider()
        Button("Move Up a Lane", systemImage: "arrow.up") {
            model.moveAudioClip(id: clip.id, byLanes: -1)
        }
        .disabled(clip.lane == 0)
        Button("Move Down a Lane", systemImage: "arrow.down") {
            model.moveAudioClip(id: clip.id, byLanes: 1)
        }
        Divider()
        Button("Delete Audio", systemImage: "trash", role: .destructive) {
            model.removeAudioClip(id: clip.id)
        }
    }

    /// Its name over a waveform of the stretch that plays, with its fades
    /// drawn in. A muted clip dims; what runs past the end of the video is
    /// struck through, since it never plays.
    private func content(for clip: RecordingAudioClip, state: StudioBlockState) -> some View {
        let style = StudioBlockStyle.audio
        let pointsPerSecond = max(scale.pointsPerSecond, 1)
        let isAlsoSelected = !state.isSelected && model.selectedAudioClipIDs.contains(clip.id)
        let runsPastEnd = clip.end > model.duration + 0.01
        return ZStack(alignment: .topLeading) {
            StudioWaveform(
                peaks: model.waveformPeaks(for: clip),
                color: style.onTint.opacity(0.55),
                from: clip.trimStart,
                to: clip.trimStart + Double(state.width / pointsPerSecond) * clip.speed,
                gain: CGFloat(clip.volume)
            )
            .padding(.top, 13)
            .padding(.bottom, 3)
            .padding(.horizontal, 2)

            StudioFadeShade(
                fadeIn: CGFloat(min(clip.fadeIn, clip.duration / 2)) * pointsPerSecond,
                fadeOut: CGFloat(min(clip.fadeOut, clip.duration / 2)) * pointsPerSecond
            )

            StudioBlockLabel(
                systemImage: clip.isMuted ? "speaker.slash.fill" : clip.isLinked ? "link" : glyph(for: clip),
                title: clip.displayName,
                detail: studioTimecode(clip.duration),
                state: state,
                color: style.onTint,
                verticalAlignment: .top
            )
            .padding(.top, 2)

            if runsPastEnd {
                StudioBlockHatch(color: style.onTint.opacity(0.35), spacing: 5, lineWidth: 1)
                    .frame(width: min(10, state.width))
                    .frame(width: state.width, height: state.height, alignment: .trailing)
                    .allowsHitTesting(false)
            }

            if state.isSelected, state.width >= 60 {
                fadeHandles(for: clip, state: state, pointsPerSecond: pointsPerSecond)
            }
        }
        .frame(width: state.width, height: state.height, alignment: .topLeading)
        .background { StudioBlockSurface(fill: style.fill(isHovering: state.isHovered)) }
        .overlay {
            // Part of a multiple selection, but not the one in the
            // inspector: a plain yellow rim, no handles.
            if isAlsoSelected {
                StudioBlockMetrics.shape
                    .strokeBorder(Color(nsColor: .systemYellow), lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .opacity(clip.isMuted ? 0.45 : 1)
        .studioBlockClip()
    }

    /// Two dots along the top of the selected clip, one where each fade
    /// ends. Dragging one sets that fade.
    private func fadeHandles(for clip: RecordingAudioClip, state: StudioBlockState, pointsPerSecond: CGFloat) -> some View {
        let fadeLimit = min(RecordingAudioClip.fadeRange.upperBound, clip.duration / 2)
        let inX = CGFloat(min(clip.fadeIn, fadeLimit)) * pointsPerSecond
        let outX = state.width - CGFloat(min(clip.fadeOut, fadeLimit)) * pointsPerSecond
        return ZStack(alignment: .topLeading) {
            StudioFadeHandle()
                .offset(x: min(max(inX, 0), state.width) - StudioFadeHandle.size / 2, y: 1)
                .gesture(fadeDrag(clip: clip, fadesIn: true, pointsPerSecond: pointsPerSecond, limit: fadeLimit))
                .help("Fade In")
            StudioFadeHandle()
                .offset(x: min(max(outX, 0), state.width) - StudioFadeHandle.size / 2, y: 1)
                .gesture(fadeDrag(clip: clip, fadesIn: false, pointsPerSecond: pointsPerSecond, limit: fadeLimit))
                .help("Fade Out")
        }
        .frame(width: state.width, height: state.height, alignment: .topLeading)
    }

    private func fadeDrag(
        clip: RecordingAudioClip,
        fadesIn: Bool,
        pointsPerSecond: CGFloat,
        limit: TimeInterval
    ) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                let seconds = Double(value.translation.width / pointsPerSecond)
                var edited = clip
                if fadesIn {
                    edited.fadeIn = min(max(clip.fadeIn + seconds, 0), limit)
                } else {
                    edited.fadeOut = min(max(clip.fadeOut - seconds, 0), limit)
                }
                model.editAudioClip(edited, actionName: "Change Audio Fade")
            }
    }

    private func glyph(for clip: RecordingAudioClip) -> String {
        clip.source == .file ? "music.note" : "waveform"
    }

    private func apply(_ edit: StudioBlockEdit<RecordingAudioClip>) {
        let base = edit.base.item
        let minimum = RecordingAudioClip.minimumDuration
        let speed = max(base.speed, 0.01)
        let invertsSnapping = NSEvent.modifierFlags.contains(.command)
        switch edit.kind {
        case .move:
            var start = max(0, base.start + edit.delta)
            // Whichever end is nearer a snap point catches on it.
            let byStart = snapped(start, excluding: base.id, inverted: invertsSnapping)
            let byEnd = snapped(start + base.duration, excluding: base.id, inverted: invertsSnapping) - base.duration
            if byStart != start, abs(byStart - start) <= abs(byEnd - start) || byEnd == start {
                start = byStart
                onSnapGuide(byStart)
            } else if byEnd != start {
                start = byEnd
                onSnapGuide(byEnd + base.duration)
            } else {
                onSnapGuide(nil)
            }
            let lanes = Int((edit.verticalTranslation / Self.laneStride).rounded())
            model.moveSelectedAudioClips(by: max(0, start) - base.start, lanes: lanes, anchor: base.id)
            return
        case .trimLeading:
            // The start can't run before the file's first sample or the
            // video's first frame.
            let target = snapped(base.start + edit.delta, excluding: base.id, inverted: invertsSnapping)
            onSnapGuide(target != base.start + edit.delta ? target : nil)
            let shift = min(max(target - base.start, -base.trimStart / speed, -base.start), base.duration - minimum)
            var edited = base
            edited.start = base.start + shift
            edited.trimStart = base.trimStart + shift * speed
            model.setAudioClip(edited)
        case .trimTrailing:
            let target = snapped(base.end + edit.delta, excluding: base.id, inverted: invertsSnapping)
            onSnapGuide(target != base.end + edit.delta ? target : nil)
            var edited = base
            edited.trimEnd = min(max(base.trimEnd + (target - base.end) * speed, base.trimStart + minimum * speed), base.fileDuration)
            model.setAudioClip(edited)
        }
    }

    private func snapped(_ time: TimeInterval, excluding id: UUID, inverted: Bool) -> TimeInterval {
        guard snaps != inverted, scale.pointsPerSecond > 0 else { return time }
        return StudioAudioConform.snapped(
            time,
            to: snapPoints(excluding: id),
            tolerance: Double(Self.snapDistance / scale.pointsPerSecond)
        )
    }

    private func snapPoints(excluding id: UUID) -> [TimeInterval] {
        if let cached = snapCache.points, snapCache.id == id { return cached }
        let points = StudioAudioConform.snapPoints(
            timeline: model.clipTimeline,
            clips: model.audioClips.filter { !model.selectedAudioClipIDs.contains($0.id) },
            excluding: id,
            playhead: model.currentTime
        ) + model.markerEditorTimes.map(\.time)
        snapCache.id = id
        snapCache.points = points
        return points
    }

    private var visibleBlocks: [StudioLaneBlock<RecordingAudioClip>] {
        let end = model.duration
        return model.audioClips
            .filter {
                $0.lane == lane && $0.start < end - 0.01
                    && visibleRange.reaches(start: $0.start, end: $0.end)
            }
            // What runs past the last frame is drawn up to it.
            .map { StudioLaneBlock(item: $0, editorStart: $0.start, editorEnd: min($0.end, end)) }
    }
}

/// The snap points of the audio edit being dragged. A plain object, so
/// filling it never redraws.
private final class StudioSnapPointCache {
    var id: UUID?
    var points: [TimeInterval]?
}

/// "Split at Playhead" in an audio clip's menu. Its own view, so asking
/// where the playhead is does not tie the whole lane to playback.
private struct StudioAudioSplitMenuItem: View {
    let model: RecordingStudioModel
    let clip: RecordingAudioClip

    var body: some View {
        Button("Split at Playhead", systemImage: "scissors") {
            model.selectAudioClip(id: clip.id)
            model.blade(at: model.currentTime)
        }
        .disabled(StudioAudioConform.split(clip, at: model.currentTime) == nil)
    }
}

/// The dot that sets a fade.
private struct StudioFadeHandle: View {
    static let size: CGFloat = 9

    var body: some View {
        Circle()
            .fill(Color(nsColor: .systemYellow))
            .overlay { Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 0.5) }
            .frame(width: Self.size, height: Self.size)
            .contentShape(Circle().inset(by: -4))
    }
}

/// A clip's fades: the block darkens toward the end it fades from, under a
/// line tracing the level.
private struct StudioFadeShade: View {
    let fadeIn: CGFloat
    let fadeOut: CGFloat

    var body: some View {
        Canvas { context, size in
            func ramp(from edge: CGFloat, to inner: CGFloat) {
                guard abs(inner - edge) >= 3 else { return }
                var wedge = Path()
                wedge.move(to: CGPoint(x: edge, y: 0))
                wedge.addLine(to: CGPoint(x: inner, y: 0))
                wedge.addLine(to: CGPoint(x: edge, y: size.height))
                wedge.closeSubpath()
                context.fill(wedge, with: .color(.black.opacity(0.28)))
                var line = Path()
                line.move(to: CGPoint(x: edge, y: size.height))
                line.addLine(to: CGPoint(x: inner, y: 0))
                context.stroke(line, with: .color(.white.opacity(0.7)), lineWidth: 1)
            }
            ramp(from: 0, to: min(fadeIn, size.width / 2))
            ramp(from: size.width, to: size.width - min(fadeOut, size.width / 2))
        }
        .allowsHitTesting(false)
    }
}

/// Rounded bars of an audio file's loudness between two file times.
private struct StudioWaveform: View {
    let peaks: [Float]
    let color: Color
    let from: TimeInterval
    let to: TimeInterval
    /// Scales the bars with the clip's level.
    var gain: CGFloat = 1

    var body: some View {
        Canvas { context, size in
            guard !peaks.isEmpty, to > from, size.width > 4 else { return }
            let perSecond = Double(RecordingAudioPeaks.peaksPerSecond)
            let bar: CGFloat = 2
            let gap: CGFloat = 2
            var path = Path()
            var clipped = Path()
            var x: CGFloat = gap
            while x < size.width - bar {
                let t0 = from + Double(x / size.width) * (to - from)
                let t1 = from + Double((x + bar) / size.width) * (to - from)
                let i0 = max(0, Int(t0 * perSecond))
                let i1 = min(peaks.count, max(i0 + 1, Int(t1 * perSecond)))
                var value: Float = 0
                if i0 < i1 {
                    for index in i0..<i1 { value = max(value, peaks[index]) }
                }
                let level = CGFloat(value) * gain
                let height = max(bar, min(1, level) * size.height)
                if level > 1 {
                    // Louder than the file can hold: clipping.
                    clipped.addRoundedRect(
                        in: CGRect(x: x, y: (size.height - height) / 2, width: bar, height: height),
                        cornerSize: CGSize(width: bar / 2, height: bar / 2)
                    )
                    x += bar + gap
                    continue
                }
                path.addRoundedRect(
                    in: CGRect(x: x, y: (size.height - height) / 2, width: bar, height: height),
                    cornerSize: CGSize(width: bar / 2, height: bar / 2)
                )
                x += bar + gap
            }
            context.fill(path, with: .color(color))
            context.fill(clipped, with: .color(Color(nsColor: .systemOrange)))
        }
        .allowsHitTesting(false)
    }
}
