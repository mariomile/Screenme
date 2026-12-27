import AVFoundation
import CoreVideo
import Foundation
import VideoToolbox

/// A flag the export loops poll, so a cancelled Task stops the work running on other threads.
final class ExportCancel: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return flag
    }

    func cancel() {
        lock.lock(); flag = true; lock.unlock()
    }

    func check() throws {
        if isCancelled { throw CancellationError() }
    }
}

/// An RGBX bitmap that video frames are drawn (and scaled) into.
final class RGBAFrame {
    let width: Int
    let height: Int
    private let context: CGContext

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.interpolationQuality = .high
    }

    var pixels: UnsafePointer<UInt8> { UnsafePointer(context.data!.assumingMemoryBound(to: UInt8.self)) }
    var bytesPerRow: Int { context.bytesPerRow }

    func draw(_ image: CGImage) {
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }

    func draw(_ pixelBuffer: CVPixelBuffer) {
        var image: CGImage?
        VTCreateCGImageFromCVPixelBuffer(pixelBuffer, options: nil, imageOut: &image)
        if let image { draw(image) }
    }
}

/// Converts video to an animated GIF with a shared adaptive palette, ordered dithering, changed-rectangle frames and
/// an infinite loop. A GIF recording becomes one when it stops, and the video editor exports them.
enum GIFExporter {
    /// The size of a GIF of a `size` video: at most `maxWidth` pixels wide (0: any width). Never scales up; dimensions are even.
    static func size(for size: CGSize, maxWidth: Int) -> CGSize {
        guard size.width > 0, size.height > 0 else { return size }
        let scale = maxWidth > 0 ? min(1, CGFloat(maxWidth) / size.width) : 1
        return CGSize(width: max(2, Int((size.width * scale).rounded()) & ~1), height: max(2, Int((size.height * scale).rounded()) & ~1))
    }

    /// Converts the video at `url` to a GIF at `fps` (at most 30), written to `output`.
    static func export(_ url: URL, to output: URL, fps: Int = 15, maxWidth: Int = 1280,
                       progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        let cancel = ExportCancel()
        do {
            try await withTaskCancellationHandler {
                try await Task.detached(priority: .userInitiated) {
                    try await encode(AVURLAsset(url: url), fps: Double(min(max(fps, 1), 30)), maxWidth: maxWidth, output: output,
                                     cancel: cancel, progress: progress)
                }.value
            } onCancel: {
                cancel.cancel()
            }
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
        progress(1)
    }

    /// Streams the GIF to `url` as frames are made.
    private static func encode(_ asset: AVURLAsset, fps: Double, maxWidth: Int, output url: URL, cancel: ExportCancel,
                               progress: @Sendable (Double) -> Void) async throws {
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw ScreenmeError.recordingFailed }
        let size = try await size(for: track.load(.naturalSize), maxWidth: maxWidth)
        let (width, height) = (Int(size.width), Int(size.height))
        let frame = RGBAFrame(width: width, height: height)
        let total = try await max(asset.load(.duration).seconds, 0.04)

        // Pass 1: a palette from a dozen frames spread over the clip.
        let builder = GIFPaletteBuilder()
        let generator = AVAssetImageGenerator(asset: asset)
        generator.maximumSize = CGSize(width: width, height: height)
        let samples = 12
        for index in 0..<samples {
            try cancel.check()
            let time = CMTime(seconds: total * (Double(index) + 0.5) / Double(samples), preferredTimescale: 600)
            if let (image, _) = try? await generator.image(at: time) {
                frame.draw(image)
                builder.add(frame.pixels, width: width, height: height, bytesPerRow: frame.bytesPerRow)
            }
        }
        let palette = builder.build(colors: VideoQuality.high.gifColors)
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw ScreenmeError.recordingFailed }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        let encoder = GIFEncoder(width: width, height: height, palette: palette, dither: VideoQuality.high.gifDither, output: handle)

        // Pass 2: read every frame in order and hold each one until the next tick of the GIF clock.
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? ScreenmeError.recordingFailed }

        let step = 1 / fps
        var tick = 0.0
        var held: CMSampleBuffer?
        var heldDrawn = false
        var changed = false
        var emitted = 0

        func emitTicks(before limit: Double) {
            while tick < limit - 1e-6, tick < total {
                if let sample = held {
                    if !heldDrawn, let buffer = CMSampleBufferGetImageBuffer(sample) {
                        frame.draw(buffer)
                        heldDrawn = true
                        changed = true
                    }
                    if changed || emitted == 0 {
                        encoder.add(frame.pixels, bytesPerRow: frame.bytesPerRow, at: tick)
                        emitted += 1
                        changed = false
                    }
                }
                tick += step
            }
        }

        while let sample = output.copyNextSampleBuffer() {
            if cancel.isCancelled {
                reader.cancelReading()
                throw CancellationError()
            }
            let time = sample.presentationTimeStamp.seconds
            emitTicks(before: time)
            held = sample
            heldDrawn = false
            progress(min(max(time / total, 0), 1) * 0.97)
        }
        if reader.status == .failed { throw reader.error ?? ScreenmeError.recordingFailed }
        emitTicks(before: total)
        guard emitted > 0 else { throw ScreenmeError.recordingFailed }
        try encoder.finishFile(endTime: total)
    }
}
