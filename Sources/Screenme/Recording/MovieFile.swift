import AVFoundation
import ScreenCaptureKit

/// One movie being written from live samples. Written in fragments, so what came before a crash can be read.
/// Not thread-safe: `StreamRecorder` uses it on its queue.
final class MovieFile {
    typealias Track = (type: SCStreamOutputType, input: AVAssetWriterInput)

    let url: URL
    private let writer: AVAssetWriter
    private let tracks: [Track]
    /// Where each track's last sample ended in the file.
    private var ends: [SCStreamOutputType: CMTime] = [:]

    /// The file's time zero is `start`. `tracks` are in the order they get in the file.
    init(_ url: URL, tracks: [Track], start: CMTime) throws {
        self.url = url
        self.tracks = tracks
        writer = try AVAssetWriter(outputURL: url, fileType: url.pathExtension == "mov" ? .mov : .mp4)
        writer.movieFragmentInterval = CMTime(value: 2, timescale: 1)
        tracks.forEach { writer.add($0.input) }
        guard writer.startWriting() else { throw writer.error ?? ScreenmeError.recordingFailed }
        writer.startSession(atSourceTime: start)
    }

    static func video(width: Int, height: Int, fps: Int, quality: VideoQuality, codec: VideoCodec = .h264) -> Track {
        track(.screen, AVAssetWriterInput(mediaType: .video, outputSettings: H264.settings(width: width, height: height, fps: fps, quality: quality,
                                                                                        realTime: true, codec: codec)))
    }

    /// The audio format is fixed: the writer converts whatever the device delivers, so the file can be set up before
    /// the first sample arrives.
    static func audio(_ type: SCStreamOutputType) -> Track {
        let channels = type == .microphone ? 1 : 2
        return track(type, AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48000,
            AVNumberOfChannelsKey: channels,
            AVEncoderBitRateKey: channels == 1 ? 96_000 : 160_000,
        ]))
    }

    private static func track(_ type: SCStreamOutputType, _ input: AVAssetWriterInput) -> Track {
        input.expectsMediaDataInRealTime = true
        return (type, input)
    }

    /// Writes `sample` at file time `time`. Each track moves forward only: a picture that would land on or
    /// before the previous one is nudged after it; audio that would repeat more than half a buffer is dropped.
    /// Smaller audio overlaps are normal: device clocks drift against the host clock and timestamps round.
    func append(_ sample: CMSampleBuffer, of type: SCStreamOutputType, at time: CMTime) throws {
        guard let input = tracks.first(where: { $0.type == type })?.input, input.isReadyForMoreMediaData else { return }
        var time = time
        if let last = ends[type] {
            if type == .screen, time <= last {
                time = CMTimeAdd(last, CMTime(value: 1, timescale: 1000))
            } else if type != .screen, CMTimeSubtract(last, time) > CMTimeMultiplyByRatio(sample.duration, multiplier: 1, divisor: 2) {
                return
            }
        }
        guard let moved = sample.shifted(by: CMTimeSubtract(sample.presentationTimeStamp, time)) else { return }
        guard input.append(moved) else {
            if writer.status == .failed { throw writer.error ?? ScreenmeError.recordingFailed }
            return
        }
        ends[type] = type == .screen ? time : CMTimeAdd(time, sample.duration)
    }

    /// Ends the file at `end`, or at its last picture when that is later. False when it could not be finished; what was
    /// written until then stays.
    func finish(at end: CMTime) async -> Bool {
        guard writer.status == .writing else { return false }
        writer.endSession(atSourceTime: CMTimeMaximum(end, ends[.screen] ?? end))
        tracks.forEach { $0.input.markAsFinished() }
        await writer.finishWriting()
        return writer.status == .completed
    }

    func discard() {
        writer.cancelWriting()
        try? FileManager.default.removeItem(at: url)
    }
}
