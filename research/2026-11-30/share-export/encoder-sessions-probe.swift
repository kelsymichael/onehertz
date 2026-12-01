import AVFoundation
import CoreVideo
import Foundation

// How many H.264 encodes can run at once before AVAssetWriter refuses the settings?
//
//   swiftc -O encoder-sessions-probe.swift -o <new folder>/probe
//   <new folder>/probe <another new folder> <how many at once>
//
// Each encode gets its own new file in the folder given, which must not exist yet. Nothing is
// removed or replaced. Run each count in its own process: past the limit, making the writer
// input can raise an exception that ends the process.
setvbuf(stdout, nil, _IONBF, 0)
let arguments = CommandLine.arguments
guard arguments.count == 3, let count = Int(arguments[2]), count > 0 else {
    print("usage: probe <new folder> <how many at once>")
    exit(2)
}
let folder = URL(fileURLWithPath: arguments[1])
guard !FileManager.default.fileExists(atPath: folder.path) else {
    print("\(folder.path) exists; give a new folder")
    exit(2)
}
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)

let settings: [String: Any] = [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: 320,
    AVVideoHeightKey: 180,
    AVVideoCompressionPropertiesKey: [
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        AVVideoQualityKey: 0.56,
        AVVideoMaxKeyFrameIntervalKey: 120,
        AVVideoAllowFrameReorderingKey: false,
    ] as [String: Any],
]

func frame(_ index: Int) -> CVPixelBuffer {
    var created: CVPixelBuffer?
    CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, &created)
    let buffer = created!
    CVPixelBufferLockBaseAddress(buffer, [])
    for plane in 0..<2 {
        let bytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane) * CVPixelBufferGetHeightOfPlane(buffer, plane)
        memset(CVPixelBufferGetBaseAddressOfPlane(buffer, plane), Int32(60 + index * 20), bytes)
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    return buffer
}

let lock = NSLock()
nonisolated(unsafe) var outcomes: [String: Int] = [:]
func note(_ outcome: String) {
    lock.lock()
    outcomes[outcome, default: 0] += 1
    lock.unlock()
}

// Every writer is made and started before any is finished, so all of them hold an encoder.
let started = DispatchSemaphore(value: 0)
let release = DispatchSemaphore(value: 0)
let group = DispatchGroup()
for index in 0..<count {
    group.enter()
    Thread.detachNewThread {
        defer { group.leave() }
        guard let writer = try? AVAssetWriter(outputURL: folder.appendingPathComponent("\(index).mp4"), fileType: .mp4) else {
            note("no writer"); started.signal(); return
        }
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
            note("canApply false"); started.signal(); return
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        guard writer.startWriting() else { note("startWriting failed"); started.signal(); return }
        writer.startSession(atSourceTime: .zero)
        while !input.isReadyForMoreMediaData { usleep(1000) }
        let first = adaptor.append(frame(0), withPresentationTime: .zero)
        started.signal()
        release.wait()
        var appended = first
        for next in 1..<3 where appended {
            while !input.isReadyForMoreMediaData { usleep(1000) }
            appended = adaptor.append(frame(next), withPresentationTime: CMTime(value: CMTimeValue(next), timescale: 60))
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        note(appended && writer.status == .completed ? "ok" : "failed: \(writer.error?.localizedDescription ?? "append")")
    }
}
for _ in 0..<count { started.wait() }
for _ in 0..<count { release.signal() }
group.wait()
print("\(count) at once: \(outcomes.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))")
