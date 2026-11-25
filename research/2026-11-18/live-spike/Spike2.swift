// Live-capture spike 2: 1 fps ScreenCaptureKit stream -> HEVC master on a real-time timeline.
// usage: spike2 <seconds> <420v|x420|xf44|BGRA> <main|main10|main422> <out.mov>
import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit
import VideoToolbox

func cpuSeconds() -> Double {
    var r = rusage()
    getrusage(RUSAGE_SELF, &r)
    return Double(r.ru_utime.tv_sec) + Double(r.ru_utime.tv_usec) / 1e6
        + Double(r.ru_stime.tv_sec) + Double(r.ru_stime.tv_usec) / 1e6
}

func fourCC(_ v: OSType) -> String {
    String(bytes: [UInt8(v >> 24 & 255), UInt8(v >> 16 & 255), UInt8(v >> 8 & 255), UInt8(v & 255)], encoding: .ascii) ?? "\(v)"
}

final class Sink: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let writer: AVAssetWriter
    let input: AVAssetWriterInput
    var first: CMTime?
    var last = CMTime.zero
    var complete = 0, idle = 0, other = 0, dropped = 0
    var dirtyFractions: [Double] = []
    var gaps: [Double] = []
    var described = false
    let area: Double

    init(url: URL, width: Int, height: Int, profile: String) throws {
        area = Double(width * height)
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        writer.movieFragmentInterval = CMTime(value: 10, timescale: 1)
        var props: [String: Any] = [
            AVVideoQualityKey: 0.75,
            AVVideoMaxKeyFrameIntervalKey: 60,
            AVVideoAllowFrameReorderingKey: false,
        ]
        switch profile {
        case "main10": props[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String
        case "main422": props[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main42210_AutoLevel as String
        default: props[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main_AutoLevel as String
        }
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: props,
        ])
        input.expectsMediaDataInRealTime = true
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen else { return }
        let info = (CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first
        let status = (info?[.status] as? Int).flatMap { SCFrameStatus(rawValue: $0) }
        guard status == .complete, let pb = CMSampleBufferGetImageBuffer(sb) else {
            if status == .idle { idle += 1 } else { other += 1 }
            return
        }
        complete += 1
        if !described {
            described = true
            print("buffer: \(fourCC(CVPixelBufferGetPixelFormatType(pb))) \(CVPixelBufferGetWidth(pb))x\(CVPixelBufferGetHeight(pb)) planes=\(CVPixelBufferGetPlaneCount(pb))")
            if let att = CVBufferCopyAttachments(pb, .shouldPropagate) as? [String: Any] {
                for key in [kCVImageBufferColorPrimariesKey, kCVImageBufferTransferFunctionKey, kCVImageBufferYCbCrMatrixKey] {
                    print("  \(key): \(att[key as String] ?? "-")")
                }
                print("  ICC profile attached: \(att[kCVImageBufferICCProfileKey as String] != nil)  CGColorSpace: \(att[kCVImageBufferCGColorSpaceKey as String].map { String(describing: $0).prefix(90) } ?? "-")")
            }
            print("  frame info keys: \(info?.keys.map { $0.rawValue }.sorted() ?? [])")
        }
        if let rects = info?[.dirtyRects] as? [[String: Any]] {
            var a = 0.0
            for r in rects { if let rect = CGRect(dictionaryRepresentation: r as CFDictionary) { a += Double(rect.width * rect.height) } }
            let scale = (info?[.scaleFactor] as? Double) ?? 1
            dirtyFractions.append(min(1, a * scale * scale / area))
        }
        let pts = sb.presentationTimeStamp
        if first == nil { first = pts }
        let t = CMTimeConvertScale(pts - first!, timescale: 600, method: .default)
        if complete > 1 { gaps.append((t - last).seconds) }
        last = t
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: t, decodeTimeStamp: .invalid)
        var retimed: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: sb, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &retimed)
        if input.isReadyForMoreMediaData, let retimed, input.append(retimed) { return }
        dropped += 1
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        print("stream stopped: \(error.localizedDescription)")
    }
}

@main
enum Spike2 {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 5, let seconds = Int(args[1]) else {
            print("usage: spike2 <seconds> <420v|x420|xf44|BGRA> <main|main10|main422> <out.mov>"); exit(2)
        }
        let formats: [String: OSType] = [
            "420v": kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            "x420": kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,
            "xf44": kCVPixelFormatType_444YpCbCr10BiPlanarFullRange,
            "BGRA": kCVPixelFormatType_32BGRA,
        ]
        guard let format = formats[args[2]] else { print("unknown pixel format"); exit(2) }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { print("no main display"); exit(1) }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let scale = CGFloat(filter.pointPixelScale)
        let cfg = SCStreamConfiguration()
        cfg.width = Int((filter.contentRect.width * scale).rounded())
        cfg.height = Int((filter.contentRect.height * scale).rounded())
        cfg.pixelFormat = format
        cfg.showsCursor = true
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        cfg.queueDepth = 3
        print("request: \(args[2]) -> \(args[3]) at \(cfg.width)x\(cfg.height) for \(seconds)s")

        let url = URL(fileURLWithPath: args[4])
        try? FileManager.default.removeItem(at: url)
        let sink = try Sink(url: url, width: cfg.width, height: cfg.height, profile: args[3])
        let stream = SCStream(filter: filter, configuration: cfg, delegate: sink)
        try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: DispatchQueue(label: "frames"))
        let cpu0 = cpuSeconds()
        try await stream.startCapture()
        try await Task.sleep(for: .seconds(seconds))
        try await stream.stopCapture()
        let cpu = cpuSeconds() - cpu0
        sink.input.markAsFinished()
        sink.writer.endSession(atSourceTime: sink.last + CMTime(value: 1, timescale: 1))
        await sink.writer.finishWriting()

        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        let n = max(1, sink.complete - sink.dropped)
        print("frames: complete=\(sink.complete) idle=\(sink.idle) other=\(sink.other) dropped=\(sink.dropped) writer=\(sink.writer.status.rawValue) error=\(String(describing: sink.writer.error))")
        let g = sink.gaps.sorted()
        if !g.isEmpty { print(String(format: "frame spacing s: min %.3f median %.3f max %.3f", g.first!, g[g.count / 2], g.last!)) }
        let d = sink.dirtyFractions.sorted()
        if !d.isEmpty { print(String(format: "changed area per frame: median %.1f%% max %.1f%%", d[d.count / 2] * 100, d.last! * 100)) }
        print(String(format: "recorder CPU %.3f s = %.2f%% of one core; %.1f CPU-ms/frame; %d bytes = %.0f KB/frame",
                     cpu, cpu / Double(seconds) * 100, cpu / Double(n) * 1e3, size, Double(size) / Double(n) / 1024))
    }
}
