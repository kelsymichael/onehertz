// Live-capture spike: 1 frame/second of the main display at native resolution, straight into HEVC.
// usage: spike <shot|stream> <seconds> <out.mov>
import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit

func cpuSeconds() -> Double {
    var r = rusage()
    getrusage(RUSAGE_SELF, &r)
    return Double(r.ru_utime.tv_sec) + Double(r.ru_utime.tv_usec) / 1e6
        + Double(r.ru_stime.tv_sec) + Double(r.ru_stime.tv_usec) / 1e6
}

final class MovieWriter: @unchecked Sendable {
    let writer: AVAssetWriter
    let input: AVAssetWriterInput
    let adaptor: AVAssetWriterInputPixelBufferAdaptor
    let fps: Int32 = 60
    var frames = 0
    var dropped = 0
    let lock = NSLock()

    init(url: URL, width: Int, height: Int) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoQualityKey: 0.8,
                AVVideoMaxKeyFrameIntervalKey: 60,
                AVVideoAllowFrameReorderingKey: false,
            ],
        ]
        input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
    }

    func append(_ buffer: CVPixelBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard input.isReadyForMoreMediaData,
              adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frames), timescale: fps))
        else { dropped += 1; return }
        frames += 1
    }

    func finish() async {
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frames), timescale: fps))
        await writer.finishWriting()
    }
}

final class StreamSink: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let movie: MovieWriter
    var complete = 0, idle = 0, other = 0
    init(movie: MovieWriter) { self.movie = movie }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen else { return }
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]]
        let raw = attachments?.first?[.status] as? Int
        let status = raw.flatMap { SCFrameStatus(rawValue: $0) }
        if status == .complete, let pb = CMSampleBufferGetImageBuffer(sb) {
            complete += 1
            movie.append(pb)
        } else if status == .idle {
            idle += 1
        } else {
            other += 1
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        print("stream stopped: \(error.localizedDescription)")
    }
}

@main
enum Spike {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 4, let seconds = Int(args[2]) else {
            print("usage: spike <shot|stream> <seconds> <out.mov>"); exit(2)
        }
        let mode = args[1]
        let url = URL(fileURLWithPath: args[3])

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else {
            print("no main display"); exit(1)
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let scale = CGFloat(filter.pointPixelScale)
        let cfg = SCStreamConfiguration()
        cfg.width = Int((filter.contentRect.width * scale).rounded())
        cfg.height = Int((filter.contentRect.height * scale).rounded())
        cfg.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        cfg.showsCursor = true
        print("mode=\(mode) display=\(display.displayID) capture=\(cfg.width)x\(cfg.height) scale=\(scale)")

        let movie = try MovieWriter(url: url, width: cfg.width, height: cfg.height)
        let clock = ContinuousClock()
        let cpu0 = cpuSeconds()
        let start = clock.now

        if mode == "shot" {
            var latencies: [Double] = []
            for i in 0..<seconds {
                let t0 = clock.now
                let sb = try await SCScreenshotManager.captureSampleBuffer(contentFilter: filter, configuration: cfg)
                let dt = clock.now - t0
                latencies.append(Double(dt.components.seconds) * 1e3 + Double(dt.components.attoseconds) / 1e15)
                if let pb = CMSampleBufferGetImageBuffer(sb) { movie.append(pb) }
                try await clock.sleep(until: start.advanced(by: .seconds(i + 1)))
            }
            let sorted = latencies.sorted()
            print(String(format: "capture latency ms: min %.1f median %.1f max %.1f",
                         sorted.first!, sorted[sorted.count / 2], sorted.last!))
        } else {
            cfg.minimumFrameInterval = CMTime(value: 1, timescale: 1)
            cfg.queueDepth = 3
            let sink = StreamSink(movie: movie)
            let stream = SCStream(filter: filter, configuration: cfg, delegate: sink)
            try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: DispatchQueue(label: "frames"))
            try await stream.startCapture()
            try await clock.sleep(until: start.advanced(by: .seconds(seconds)))
            try await stream.stopCapture()
            print("stream frames: complete=\(sink.complete) idle=\(sink.idle) other=\(sink.other)")
        }

        let cpuCapture = cpuSeconds() - cpu0
        let t1 = clock.now
        await movie.finish()
        let fin = clock.now - t1
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        print("frames written=\(movie.frames) dropped=\(movie.dropped) status=\(movie.writer.status.rawValue) error=\(String(describing: movie.writer.error))")
        print(String(format: "process CPU %.3f s over %d s = %.2f%% of one core; %.1f CPU-ms/frame",
                     cpuCapture, seconds, cpuCapture / Double(seconds) * 100,
                     movie.frames > 0 ? cpuCapture / Double(movie.frames) * 1e3 : 0))
        print(String(format: "finalize %.1f ms; file %d bytes = %.0f KB/frame",
                     Double(fin.components.attoseconds) / 1e15 + Double(fin.components.seconds) * 1e3,
                     size, movie.frames > 0 ? Double(size) / Double(movie.frames) / 1024 : 0))
    }
}
