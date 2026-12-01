import AVFoundation
import CoreVideo
import CoreMedia
import Foundation

setvbuf(stdout, nil, _IONBF, 0)
setvbuf(stderr, nil, _IONBF, 0)
let args = CommandLine.arguments
guard args.count == 3 else { print("usage: canapply <new folder> <case>"); exit(2) }
let folder = args[1]
let name = args[2]
if FileManager.default.fileExists(atPath: folder) { print("ERROR: exists \(folder)"); exit(2) }
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
let outURL = URL(fileURLWithPath: folder).appendingPathComponent("out.mp4")

var width = 1920, height = 1080
var props: [String: Any] = [
    AVVideoQualityKey: 0.56,
    AVVideoMaxKeyFrameIntervalKey: 120,
    AVVideoAllowFrameReorderingKey: false,
    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
]
var extraTop: [String: Any] = [:]
switch name {
case "high-1080": break
case "high-1440": width = 2560; height = 1440
case "high-2160": width = 3840; height = 2160
case "high-2304": width = 4096; height = 2304
case "high-2880": width = 5120; height = 2880
case "high-180": width = 320; height = 180
case "high-odd": width = 1671; height = 1081
case "noprofile-1080": props[AVVideoProfileLevelKey] = nil
case "badprofile": props[AVVideoProfileLevelKey] = "HEVC_Main_AutoLevel"
case "nonsense-profile": props[AVVideoProfileLevelKey] = "H264_Nonsense"
case "keyint-seconds":
    props[AVVideoMaxKeyFrameIntervalKey] = nil
    props[AVVideoMaxKeyFrameIntervalDurationKey] = 2.0
case "expected-rate": props[AVVideoExpectedSourceFrameRateKey] = 60
case "scaling-key": extraTop[AVVideoScalingModeKey] = AVVideoScalingModeResize
default: print("unknown case"); exit(2)
}
// also test scaling key on every case? Report separately via case scaling-key.
var settings: [String: Any] = [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: width, AVVideoHeightKey: height,
    AVVideoCompressionPropertiesKey: props,
    AVVideoColorPropertiesKey: [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_IEC_sRGB,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
    ],
]
for (k, v) in extraTop { settings[k] = v }
print("case=\(name) settings=\(settings)")

let writer = try AVAssetWriter(outputURL: outURL, fileType: .mp4)
print("canApply=\(writer.canApply(outputSettings: settings, forMediaType: .video))")

let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
input.expectsMediaDataInRealTime = false
let sw = 1920, sh = 1080
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
    kCVPixelBufferWidthKey as String: sw, kCVPixelBufferHeightKey as String: sh,
])
print("canAdd=\(writer.canAdd(input))")
writer.add(input)
let ok = writer.startWriting()
print("startWriting=\(ok) error=\(String(describing: writer.error))")
if !ok { exit(1) }
writer.startSession(atSourceTime: .zero)

func makeFrame(_ n: Int) -> CVPixelBuffer {
    var pb: CVPixelBuffer?
    CVPixelBufferCreate(nil, sw, sh, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, &pb)
    let b = pb!
    CVPixelBufferLockBaseAddress(b, [])
    let y = CVPixelBufferGetBaseAddressOfPlane(b, 0)!.assumingMemoryBound(to: UInt8.self)
    let ys = CVPixelBufferGetBytesPerRowOfPlane(b, 0)
    for r in 0..<sh { for c in 0..<sw { y[r * ys + c] = UInt8(truncatingIfNeeded: (c + n * 40) ^ (r + n)) } }
    let uv = CVPixelBufferGetBaseAddressOfPlane(b, 1)!.assumingMemoryBound(to: UInt8.self)
    let uvs = CVPixelBufferGetBytesPerRowOfPlane(b, 1)
    for r in 0..<(sh / 2) { for c in 0..<sw { uv[r * uvs + c] = UInt8(truncatingIfNeeded: 128 + (c % 2 == 0 ? n : -n)) } }
    CVPixelBufferUnlockBaseAddress(b, [])
    return b
}
for i in 0..<4 {
    var spins = 0
    while !input.isReadyForMoreMediaData && spins < 5000 { usleep(1000); spins += 1 }
    if !adaptor.append(makeFrame(i), withPresentationTime: CMTime(value: Int64(i), timescale: 1)) {
        print("append failed at \(i): \(String(describing: writer.error))"); break
    }
}
input.markAsFinished()
let sem = DispatchSemaphore(value: 0)
writer.finishWriting { sem.signal() }
sem.wait()
print("final status=\(writer.status.rawValue) error=\(String(describing: writer.error))")
let size = (try? FileManager.default.attributesOfItem(atPath: outURL.path)[.size] as? NSNumber)?.intValue ?? -1
print("file size=\(size)")
if writer.status != .completed { exit(1) }

let asset = AVURLAsset(url: outURL)
let tsem = DispatchSemaphore(value: 0)
Task {
    do {
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard let t = tracks.first else { print("no video track"); tsem.signal(); return }
        let fds = try await t.load(.formatDescriptions)
        guard let fd = fds.first else { print("no fd"); tsem.signal(); return }
        let dims = CMVideoFormatDescriptionGetDimensions(fd)
        let sub = CMFormatDescriptionGetMediaSubType(fd)
        let fourcc = String(bytes: [UInt8((sub >> 24) & 255), UInt8((sub >> 16) & 255), UInt8((sub >> 8) & 255), UInt8(sub & 255)], encoding: .ascii) ?? "?"
        print("codec=\(fourcc) dims=\(dims.width)x\(dims.height)")
        let exts = CMFormatDescriptionGetExtensions(fd) as? [String: Any] ?? [:]
        if let atoms = exts["SampleDescriptionExtensionAtoms"] as? [String: Any], let avcC = atoms["avcC"] as? Data {
            let b = [UInt8](avcC)
            print("avcC profile_idc=\(b[1]) level_idc=\(b[3]) (bytes: \(b.prefix(4).map{String($0)}.joined(separator: ",")))")
        } else { print("no avcC atom; exts keys=\(exts.keys)") }
        for k in ["ColorPrimaries", "TransferFunction", "YCbCrMatrix", "FullRangeVideo"] {
            print("\(k)=\(String(describing: exts[k]))")
        }
    } catch { print("read error \(error)") }
    tsem.signal()
}
tsem.wait()
