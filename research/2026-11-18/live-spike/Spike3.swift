// Spike 3. Never deletes anything; refuses to write over an existing file.
//   spike3 probe <w> <h>
//   spike3 writer <profileString> <colour: p3srgb|p3709|none> <new-out.mov>   (synthetic xf44 frames, no capture)
//   spike3 matrix                                                              (live: xf44 vs BGRA of the same screen)
import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit
import VideoToolbox

func probe(_ w: Int32, _ h: Int32) {
    var eid: CFString?
    var props: CFDictionary?
    let spec = [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true] as CFDictionary
    let r = VTCopySupportedPropertyDictionaryForEncoder(width: w, height: h, codecType: kCMVideoCodecType_HEVC, encoderSpecification: spec, encoderIDOut: &eid, supportedPropertiesOut: &props)
    print("status \(r) encoder \(eid as String? ?? "nil")")
    if let p = props as? [String: Any], let pl = p[kVTCompressionPropertyKey_ProfileLevel as String] as? [String: Any] {
        for (k, v) in pl { if let list = v as? [String] { print("ProfileLevel \(k):", list.filter { $0.contains("AutoLevel") }) } }
    }
    print("constants: 422=\(kVTProfileLevel_HEVC_Main42210_AutoLevel) main10=\(kVTProfileLevel_HEVC_Main10_AutoLevel) main=\(kVTProfileLevel_HEVC_Main_AutoLevel)")
}

func makeXF44(_ w: Int, _ h: Int, shift: Int) -> CVPixelBuffer {
    var pb: CVPixelBuffer?
    let attrs = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
    CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_444YpCbCr10BiPlanarFullRange, attrs, &pb)
    let b = pb!
    CVPixelBufferLockBaseAddress(b, [])
    let y = CVPixelBufferGetBaseAddressOfPlane(b, 0)!.assumingMemoryBound(to: UInt16.self)
    let ys = CVPixelBufferGetBytesPerRowOfPlane(b, 0) / 2
    let c = CVPixelBufferGetBaseAddressOfPlane(b, 1)!.assumingMemoryBound(to: UInt16.self)
    let cs = CVPixelBufferGetBytesPerRowOfPlane(b, 1) / 2
    for row in 0..<h {
        for col in 0..<w {
            y[row * ys + col] = UInt16(((col + shift * 8) % 1024) << 6)
            c[row * cs + col * 2] = UInt16((row % 1024) << 6)
            c[row * cs + col * 2 + 1] = UInt16(((col / 4) % 1024) << 6)
        }
    }
    CVPixelBufferUnlockBaseAddress(b, [])
    return b
}

func writerTest(profile: String, colour: String, out: String) async {
    guard !FileManager.default.fileExists(atPath: out) else { print("refusing: \(out) exists"); exit(2) }
    let w = 3024, h = 1964
    var props: [String: Any] = [
        AVVideoProfileLevelKey: profile,
        AVVideoQualityKey: 0.75,
        AVVideoMaxKeyFrameIntervalKey: 60,
        AVVideoAllowFrameReorderingKey: false,
    ]
    _ = props.removeValue(forKey: "none")
    var settings: [String: Any] = [AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: w, AVVideoHeightKey: h, AVVideoCompressionPropertiesKey: props]
    if colour == "p3srgb" {
        settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_P3_D65, AVVideoTransferFunctionKey: AVVideoTransferFunction_IEC_sRGB, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
    } else if colour == "p3srgb601" {
        settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_P3_D65, AVVideoTransferFunctionKey: AVVideoTransferFunction_IEC_sRGB, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_601_4]
    } else if colour == "p3709" {
        settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_P3_D65, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
    }
    do {
        let writer = try AVAssetWriter(outputURL: URL(fileURLWithPath: out), fileType: .mov)
        print("canApply:", writer.canApply(outputSettings: settings, forMediaType: .video))
        writer.movieFragmentInterval = CMTime(value: 5, timescale: 1)
        writer.initialMovieFragmentInterval = CMTime(value: 1, timescale: 1)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = true
        input.mediaTimeScale = 15360
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        guard writer.startWriting() else { print("startWriting failed:", writer.error as Any); return }
        writer.startSession(atSourceTime: .zero)
        for i in 0..<8 {
            let pb = makeXF44(w, h, shift: i)
            CVBufferSetAttachment(pb, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_P3_D65, .shouldPropagate)
            CVBufferSetAttachment(pb, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_sRGB, .shouldPropagate)
            CVBufferSetAttachment(pb, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_601_4, .shouldPropagate)
            while !input.isReadyForMoreMediaData { try? await Task.sleep(for: .milliseconds(5)) }
            if !adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 1)) { print("append failed at \(i):", writer.error as Any); break }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 8, timescale: 1))
        await writer.finishWriting()
        print("writer status \(writer.status.rawValue) error \(String(describing: writer.error))")
    } catch { print("error:", error) }
}

func grab(_ filter: SCContentFilter, _ format: OSType, w: Int, h: Int, matrix: Bool) async throws -> CVPixelBuffer {
    let cfg = SCStreamConfiguration()
    cfg.width = w; cfg.height = h
    cfg.pixelFormat = format
    cfg.showsCursor = false
    cfg.colorSpaceName = CGColorSpace.displayP3
    if matrix { cfg.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2 }
    let sb = try await SCScreenshotManager.captureSampleBuffer(contentFilter: filter, configuration: cfg)
    return CMSampleBufferGetImageBuffer(sb)!
}

func describe(_ pb: CVPixelBuffer, _ label: String) {
    let att = (CVBufferCopyAttachments(pb, .shouldPropagate) as? [String: Any]) ?? [:]
    print("\(label): primaries=\(att[kCVImageBufferColorPrimariesKey as String] ?? "-") transfer=\(att[kCVImageBufferTransferFunctionKey as String] ?? "-") matrix=\(att[kCVImageBufferYCbCrMatrixKey as String] ?? "-") cs=\(att[kCVImageBufferCGColorSpaceKey as String].map { String(String(describing: $0).suffix(60)) } ?? "-")")
}

func matrixTest() async throws {
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    let display = content.displays.first { $0.displayID == CGMainDisplayID() }!
    let filter = SCContentFilter(display: display, excludingWindows: [])
    let s = CGFloat(filter.pointPixelScale)
    let w = Int((filter.contentRect.width * s).rounded()), h = Int((filter.contentRect.height * s).rounded())
    print("display \(w)x\(h) scale \(s)")
    for useMatrix in [false, true] {
        let bgra = try await grab(filter, kCVPixelFormatType_32BGRA, w: w, h: h, matrix: false)
        let yuv = try await grab(filter, kCVPixelFormatType_444YpCbCr10BiPlanarFullRange, w: w, h: h, matrix: useMatrix)
        describe(bgra, "BGRA"); describe(yuv, "xf44 colorMatrix set=\(useMatrix)")
        CVPixelBufferLockBaseAddress(bgra, .readOnly); CVPixelBufferLockBaseAddress(yuv, .readOnly)
        let rgb = CVPixelBufferGetBaseAddress(bgra)!.assumingMemoryBound(to: UInt8.self)
        let rs = CVPixelBufferGetBytesPerRow(bgra)
        let yp = CVPixelBufferGetBaseAddressOfPlane(yuv, 0)!.assumingMemoryBound(to: UInt16.self)
        let ys = CVPixelBufferGetBytesPerRowOfPlane(yuv, 0) / 2
        let cp = CVPixelBufferGetBaseAddressOfPlane(yuv, 1)!.assumingMemoryBound(to: UInt16.self)
        let cs = CVPixelBufferGetBytesPerRowOfPlane(yuv, 1) / 2
        let cands: [(String, Double, Double, Bool)] = [("709 full", 0.2126, 0.0722, true), ("601 full", 0.299, 0.114, true), ("2020 full", 0.2627, 0.0593, true), ("709 video", 0.2126, 0.0722, false), ("601 video", 0.299, 0.114, false)]
        var sums = [Double](repeating: 0, count: cands.count)
        var worst = [Double](repeating: 0, count: cands.count)
        var n = 0.0
        var row = 3
        while row < h {
            var col = 3
            while col < w {
                let y10 = Double(yp[row * ys + col] >> 6), cb10 = Double(cp[row * cs + col * 2] >> 6), cr10 = Double(cp[row * cs + col * 2 + 1] >> 6)
                let b8 = Double(rgb[row * rs + col * 4]), g8 = Double(rgb[row * rs + col * 4 + 1]), r8 = Double(rgb[row * rs + col * 4 + 2])
                if max(r8, g8, b8) - min(r8, g8, b8) < 80 { col += 7; continue }
                for (i, c) in cands.enumerated() {
                    let (kr, kb) = (c.1, c.2)
                    let y = c.3 ? y10 / 1023 : (y10 - 64) / 876
                    let cb = c.3 ? (cb10 - 512) / 1023 : (cb10 - 512) / 896
                    let cr = c.3 ? (cr10 - 512) / 1023 : (cr10 - 512) / 896
                    let r = y + 2 * (1 - kr) * cr, b = y + 2 * (1 - kb) * cb
                    let g = (y - kr * r - kb * b) / (1 - kr - kb)
                    let e = (abs(r * 255 - r8) + abs(g * 255 - g8) + abs(b * 255 - b8)) / 3
                    sums[i] += e; worst[i] = max(worst[i], e)
                }
                n += 1; col += 7
            }
            row += 7
        }
        print("  saturated pixels sampled:", Int(n)); for (i, c) in cands.enumerated() { print(String(format: "  %@: mean abs error %.3f levels (max %.1f)", c.0, sums[i] / n, worst[i])) }
        CVPixelBufferUnlockBaseAddress(bgra, .readOnly); CVPixelBufferUnlockBaseAddress(yuv, .readOnly)
    }
}

@main
enum Spike3 {
    static func main() async throws {
        let a = CommandLine.arguments
        switch a.count > 1 ? a[1] : "" {
        case "probe" where a.count == 4: probe(Int32(a[2])!, Int32(a[3])!)
        case "writer" where a.count == 5: await writerTest(profile: a[2], colour: a[3], out: a[4])
        case "matrix": try await matrixTest()
        default: print("usage: spike3 probe <w> <h> | writer <profile> <p3srgb|p3709|none> <new-out.mov> | matrix"); exit(2)
        }
    }
}
