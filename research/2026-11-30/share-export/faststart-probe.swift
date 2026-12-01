import AVFoundation
import CoreVideo
import Foundation

setvbuf(stdout, nil, _IONBF, 0)
let args = CommandLine.arguments
guard args.count == 3 else { print("usage: faststart <new folder> <0|1>"); exit(2) }
let folder = args[1]
let optimize = args[2] == "1"
if FileManager.default.fileExists(atPath: folder) { print("ERROR: exists \(folder)"); exit(2) }
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
let outURL = URL(fileURLWithPath: folder).appendingPathComponent("out.mp4")

let w = 640, h = 360
let writer = try AVAssetWriter(outputURL: outURL, fileType: .mp4)
writer.shouldOptimizeForNetworkUse = optimize
let settings: [String: Any] = [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: w, AVVideoHeightKey: h,
    AVVideoCompressionPropertiesKey: [
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        AVVideoQualityKey: 0.56,
        AVVideoMaxKeyFrameIntervalKey: 120,
        AVVideoAllowFrameReorderingKey: false,
    ] as [String: Any],
]
let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
input.expectsMediaDataInRealTime = false
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
    kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
])
writer.add(input)
guard writer.startWriting() else { print("startWriting failed: \(String(describing: writer.error))"); exit(1) }
writer.startSession(atSourceTime: .zero)

func makeFrame(_ n: Int) -> CVPixelBuffer {
    var pb: CVPixelBuffer?
    CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, &pb)
    let b = pb!
    CVPixelBufferLockBaseAddress(b, [])
    let y = CVPixelBufferGetBaseAddressOfPlane(b, 0)!.assumingMemoryBound(to: UInt8.self)
    let ys = CVPixelBufferGetBytesPerRowOfPlane(b, 0)
    for r in 0..<h { for c in 0..<w { y[r * ys + c] = UInt8(truncatingIfNeeded: (c + n * 4) ^ (r + n)) } }
    let uv = CVPixelBufferGetBaseAddressOfPlane(b, 1)!.assumingMemoryBound(to: UInt8.self)
    let uvs = CVPixelBufferGetBytesPerRowOfPlane(b, 1)
    for r in 0..<(h / 2) { for c in 0..<w { uv[r * uvs + c] = UInt8(truncatingIfNeeded: 128 + (c % 2 == 0 ? n : -n)) } }
    CVPixelBufferUnlockBaseAddress(b, [])
    return b
}

// watcher
let t0 = DispatchTime.now().uptimeNanoseconds
let lock = NSLock()
var seen: [String: Double] = [:]
var order: [String] = []
var stop = false
let watcher = Thread {
    while true {
        lock.lock(); let s = stop; lock.unlock()
        if s { break }
        if let names = try? FileManager.default.contentsOfDirectory(atPath: folder) {
            let t = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
            lock.lock()
            for n in names where seen[n] == nil { seen[n] = t; order.append(n) }
            lock.unlock()
        }
        usleep(1000)
    }
}
watcher.start()

for i in 0..<240 {
    while !input.isReadyForMoreMediaData { usleep(1000) }
    if !adaptor.append(makeFrame(i), withPresentationTime: CMTime(value: Int64(i), timescale: 60)) {
        print("append failed at \(i): \(String(describing: writer.error))"); break
    }
}
input.markAsFinished()
let sem = DispatchSemaphore(value: 0)
writer.finishWriting { sem.signal() }
sem.wait()
lock.lock(); stop = true; lock.unlock()
usleep(20000)

print("optimize=\(optimize)")
print("names ever seen:")
lock.lock()
for n in order { print(String(format: "  %@ first seen at %.1f ms", n, seen[n]!)) }
lock.unlock()
func listing() -> String {
    let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted()
    return names.map { n in
        let sz = (try? FileManager.default.attributesOfItem(atPath: folder + "/" + n)[.size] as? NSNumber)?.intValue ?? -1
        return "\(n) (\(sz) B)"
    }.joined(separator: ", ")
}
print("listing right after finishWriting: \(listing())")
print("writer status=\(writer.status.rawValue) error=\(String(describing: writer.error))")
sleep(3)
print("listing 3 s later: \(listing())")

let data = try Data(contentsOf: outURL)
var off = 0
var boxes: [String] = []
while off + 8 <= data.count {
    var size = Int(data[off]) << 24 | Int(data[off+1]) << 16 | Int(data[off+2]) << 8 | Int(data[off+3])
    let type = String(bytes: data[(off+4)..<(off+8)], encoding: .ascii) ?? "????"
    if size == 1 && off + 16 <= data.count {
        size = 0
        for k in 8..<16 { size = size << 8 | Int(data[off+k]) }
    }
    if size == 0 { size = data.count - off }
    boxes.append("\(type)@\(off) size=\(size)")
    off += size
    if size < 8 { break }
}
print("top-level boxes: \(boxes.joined(separator: " | "))")
