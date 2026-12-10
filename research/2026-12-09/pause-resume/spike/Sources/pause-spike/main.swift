// Spike: does one master take a pause, with the capture stream stopped and a new one started?
// usage: pause-spike record <new folder> <pause seconds> [kill]   |   pause-spike inspect <master.mov>
// Creates only new files; an existing folder is an error. Never deletes or overwrites.
import AVFoundation
import CoreMedia
import Foundation
import OneHertzCore
import ScreenCaptureKit

setvbuf(stdout, nil, _IONBF, 0)
let t0 = Date()
func log(_ s: String) { print(String(format: "%7.2f  %@", Date().timeIntervalSince(t0), s)) }

final class Grabber: NSObject, SCStreamOutput, SCStreamDelegate {
    let queue = DispatchQueue(label: "spike.frames")
    var latest: CVPixelBuffer?
    var count = 0
    var stopped: String?
    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let info = (CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, let status = SCFrameStatus(rawValue: raw), status == .complete || status == .started,
              let buffer = CMSampleBufferGetImageBuffer(sb) else { return }
        latest = buffer
        count += 1
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) { stopped = error.localizedDescription }
    func take() -> CVPixelBuffer? { queue.sync { latest } }
    func frames() -> Int { queue.sync { count } }
}

func makeStream(_ grabber: Grabber) async throws -> (SCStream, Int, Int, MasterProfile) {
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    let display = content.displays.first { $0.displayID == CGMainDisplayID() }!
    let filter = SCContentFilter(display: display, excludingWindows: [])
    let scale = Double(filter.pointPixelScale)
    let width = Int((Double(filter.contentRect.width) * scale).rounded()) & ~1
    let height = Int((Double(filter.contentRect.height) * scale).rounded()) & ~1
    let profile = MasterProfile.best(width: width, height: height)
    let c = SCStreamConfiguration()
    c.width = width; c.height = height; c.pixelFormat = profile.pixelFormat
    c.colorSpaceName = CGColorSpace.displayP3
    c.minimumFrameInterval = CMTime(value: 1, timescale: 2); c.queueDepth = 5
    let stream = SCStream(filter: filter, configuration: c, delegate: grabber)
    try stream.addStreamOutput(grabber, type: .screen, sampleHandlerQueue: grabber.queue)
    try await stream.startCapture()
    return (stream, width, height, profile)
}

func size(_ url: URL) -> Int { ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int) ?? -1 }

func inspect(_ url: URL) async throws {
    let asset = AVURLAsset(url: url)
    let track = try await asset.loadTracks(withMediaType: .video).first!
    let duration = try await asset.load(.duration)
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    reader.add(output); reader.startReading()
    var times: [Double] = []; var keys = 0; var bytes = 0
    while let sb = output.copyNextSampleBuffer() {
        guard CMSampleBufferGetNumSamples(sb) > 0 else { continue }
        times.append(CMSampleBufferGetPresentationTimeStamp(sb).seconds)
        bytes += CMSampleBufferGetTotalSampleSize(sb)
        let att = (CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[CFString: Any]])?.first
        if (att?[kCMSampleAttachmentKey_NotSync] as? Bool) != true { keys += 1 }
    }
    let gaps = zip(times.dropFirst(), times).map { $0 - $1 }
    log("inspect: \(times.count) frames, duration \(duration.seconds) s, keyframes \(keys), sample bytes \(bytes), reader status \(reader.status.rawValue)")
    log("inspect: times \(times.map { String(format: "%.3f", $0) }.joined(separator: " "))")
    log("inspect: spacing min \(gaps.min() ?? 0) max \(gaps.max() ?? 0)")
}

func record(folder: URL, pause: Double, kill killMidPause: Bool) async throws {
    guard !FileManager.default.fileExists(atPath: folder.path) else { fatalError("exists: \(folder.path)") }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let master = folder.appendingPathComponent("master.mov")
    let a = Grabber()
    var mark = Date()
    let (streamA, width, height, profile) = try await makeStream(a)
    log("stream A started in \(Date().timeIntervalSince(mark)) s; \(width)x\(height) \(profile.rawValue)")
    while a.take() == nil { try await Task.sleep(for: .milliseconds(20)) }
    log("stream A first frame \(Date().timeIntervalSince(mark)) s after asking")
    let writer = try MasterWriter(url: master, settings: .init(width: width, height: height, profile: profile, quality: 0.75))
    let before = 8
    for i in 0..<before {
        let ok = try writer.append(a.take()!, at: CMTime(value: CMTimeValue(i), timescale: 1))
        log("frame \(i) appended=\(ok) file \(size(master))")
        try await Task.sleep(for: .seconds(1))
    }
    mark = Date()
    try await streamA.stopCapture()
    log("PAUSE: stream A stopped in \(Date().timeIntervalSince(mark)) s; file \(size(master)); A delivered \(a.frames())")
    a.queue.sync { a.latest = nil }
    if killMidPause {
        try await Task.sleep(for: .seconds(pause / 2))
        log("killing self mid-pause; file \(size(master))")
        kill(getpid(), SIGKILL)
    }
    try await Task.sleep(for: .seconds(pause))
    log("pause over; file \(size(master)); A delivered \(a.frames()) (unchanged = nothing captured)")
    let b = Grabber()
    mark = Date()
    let (streamB, w2, h2, _) = try await makeStream(b)
    log("RESUME: stream B started in \(Date().timeIntervalSince(mark)) s; \(w2)x\(h2)")
    while b.take() == nil { try await Task.sleep(for: .milliseconds(20)) }
    log("stream B first frame \(Date().timeIntervalSince(mark)) s after asking")
    for i in before..<(before + 8) {
        let ok = try writer.append(b.take()!, at: CMTime(value: CMTimeValue(i), timescale: 1))
        log("frame \(i) appended=\(ok) file \(size(master))")
        try await Task.sleep(for: .seconds(1))
    }
    try await writer.finish()
    try await streamB.stopCapture()
    log("finished; frames \(writer.frameCount); file \(size(master)); A stopped-with-error: \(a.stopped ?? "no"); B: \(b.stopped ?? "no")")
    try await inspect(master)
}

let args = CommandLine.arguments
do {
    if args.count >= 3, args[1] == "inspect" {
        try await inspect(URL(fileURLWithPath: args[2]))
    } else if args.count >= 4, args[1] == "record", let pause = Double(args[3]) {
        try await record(folder: URL(fileURLWithPath: args[2]), pause: pause, kill: args.count > 4 && args[4] == "kill")
    } else {
        print("usage: pause-spike record <new folder> <pause seconds> [kill] | pause-spike inspect <master.mov>")
        exit(2)
    }
} catch {
    log("ERROR: \(error)")
    exit(1)
}
