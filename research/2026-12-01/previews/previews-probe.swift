import AVFoundation
import CoreVideo
import Foundation

// Times the live preview and the card thumbnail at 5120 × 2880 with the package's own code,
// then checks their colour on flat frames and the preview's downscale on a checkerboard.
//
//   swiftc -O -parse-as-library -target arm64-apple-macos27.0 \
//     Sources/OneHertzCore/*.swift research/2026-12-01/previews/previews-probe.swift -o <new folder>/probe
//   <new folder>/probe <another new folder>
//
// Writes a synthetic 5K master and a few small ones into the folder given, which must not
// exist yet. Nothing is removed or replaced. Synthetic frames only; no screen capture.

@main @MainActor enum PreviewsProbe {
    nonisolated static let (width, height) = (5120, 2880)

    static func main() async throws {
        setvbuf(stdout, nil, _IONBF, 0)
        let arguments = CommandLine.arguments
        guard arguments.count == 2 else {
            print("usage: probe <new folder>")
            exit(2)
        }
        let folder = URL(fileURLWithPath: arguments[1])
        guard !FileManager.default.fileExists(atPath: folder.path) else {
            print("\(folder.path) exists; give a new folder")
            exit(2)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)

        // Live preview: one captured-format frame, converted 20 times.
        for format in [kCVPixelFormatType_444YpCbCr10BiPlanarFullRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange] {
            let buffer = frame(0, format: format)
            ColourTags.screenCaptureTenBit.apply(to: buffer)
            nonisolated(unsafe) let made = buffer
            let captured = CVReadOnlyPixelBuffer(unsafeBuffer: made)
            var image: CGImage?
            let times = (0..<20).map { _ in milliseconds { image = FramePreview.image(of: captured, maxWidth: 480) } }
            print("preview \(name(format)) \(width)x\(height) -> \(image!.width)x\(image!.height): \(summary(times))")
        }

        // Card thumbnail: a master of 130 frames, a keyframe every 60, as the recorder writes.
        let profile = MasterProfile.best(width: width, height: height)
        let master = folder.appendingPathComponent("master.mov")
        let writer = try MasterWriter(url: master, settings: .init(width: width, height: height, profile: profile))
        for index in 0..<130 {
            var appended = false
            for _ in 0..<2000 where !appended {
                appended = try writer.append(frame(index, format: profile.pixelFormat), at: CMTime(value: CMTimeValue(index), timescale: 1))
                if !appended { try await Task.sleep(for: .milliseconds(2)) }
            }
        }
        try await writer.finish()
        let bytes = (try FileManager.default.attributesOfItem(atPath: master.path)[.size] as? Int) ?? 0
        print("master \(profile.rawValue) 130 frames, \(bytes / 130 / 1000) KB a frame")

        var all: [Double] = []
        for second in [0.0, 5, 30, 55, 59, 61, 90, 119, 129] {
            var image: CGImage?
            var times: [Double] = []
            for _ in 0..<5 {
                times.append(try await asyncMilliseconds { image = try await Thumbnail.image(master: master, at: second) })
            }
            all += times
            print("thumbnail at \(Int(second)) s -> \(image!.width)x\(image!.height), \(image!.bitsPerComponent)-bit \(image!.colorSpace?.name.map { $0 as String } ?? "unnamed colour space"): \(summary(times))")
        }
        print("thumbnail, all seconds: \(summary(all))")

        // The same generator with other tolerances, to choose one.
        for tolerance in [0.0, 5, 30] {
            var times: [Double] = []
            for second in [0.0, 5, 30, 55, 59, 61, 90, 119, 129] {
                for _ in 0..<3 {
                    times.append(try await asyncMilliseconds {
                        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: master))
                        generator.appliesPreferredTrackTransform = true
                        generator.maximumSize = CGSize(width: 640, height: 640)
                        generator.requestedTimeToleranceBefore = CMTime(seconds: tolerance, preferredTimescale: 600)
                        generator.requestedTimeToleranceAfter = CMTime(seconds: tolerance, preferredTimescale: 600)
                        _ = try await generator.image(at: CMTime(seconds: min(second, 129), preferredTimescale: 600))
                    })
                }
            }
            print("generator, tolerance \(Int(tolerance)) s, all seconds: \(summary(times))")
        }

        try await colour(in: folder)
        checkerboard()
    }

    /// Flat Display P3 frames, stored as the capture stores them, through the preview and
    /// through a small master and its thumbnail. 8-bit R'G'B' at the middle of the picture.
    static func colour(in folder: URL) async throws {
        let patches: [(String, Double, Double, Double)] = [
            ("grey", 0.5, 0.5, 0.5), ("red", 0.80, 0.25, 0.20), ("blue", 0.25, 0.35, 0.85), ("pink", 0.9, 0.5, 0.7),
        ]
        let xf44 = kCVPixelFormatType_444YpCbCr10BiPlanarFullRange
        for (name, red, green, blue) in patches {
            print("\(name) wanted \(red * 255), \(green * 255), \(blue * 255)")
            for (label, format, matrix) in [
                ("preview xf44", xf44, kCVImageBufferYCbCrMatrix_ITU_R_601_4 as CFString?),
                ("preview 420v", kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVImageBufferYCbCrMatrix_ITU_R_601_4),
                ("preview xf44 tagged BT.709", xf44, kCVImageBufferYCbCrMatrix_ITU_R_709_2),
                ("preview xf44 untagged", xf44, nil),
            ] {
                let buffer = flat(red, green, blue, format: format, width: 1280, height: 720)
                if let matrix {
                    ColourTags.screenCaptureTenBit.apply(to: buffer)
                    CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, matrix, .shouldPropagate)
                }
                nonisolated(unsafe) let made = buffer
                let image = FramePreview.image(of: CVReadOnlyPixelBuffer(unsafeBuffer: made))!
                print("  \(label): \(middle(of: image))")
            }
            for profile in MasterProfile.supported(width: 640, height: 360) where profile != .main {
                let master = folder.appendingPathComponent("\(name)-\(profile.rawValue).mov")
                let writer = try MasterWriter(url: master, settings: .init(width: 640, height: 360, profile: profile))
                for second in 0..<2 {
                    var appended = false
                    for _ in 0..<2000 where !appended {
                        appended = try writer.append(flat(red, green, blue, format: profile.pixelFormat, width: 640, height: 360),
                                                     at: CMTime(value: CMTimeValue(second), timescale: 1))
                        if !appended { try await Task.sleep(for: .milliseconds(2)) }
                    }
                }
                try await writer.finish()
                let image = try await Thumbnail.image(master: master, at: 0, maxPixelSize: 320)
                print("  thumbnail \(profile.rawValue): \(middle(of: image))")
                if name == "grey" {
                    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: master))
                    let own = try await generator.image(at: .zero).image
                    print("  the generator's own picture: \(own.bitsPerComponent)-bit, \(own.colorSpace.map { CFCopyDescription($0) as String } ?? "no colour space")")
                }
            }
        }
    }

    /// A 1-pixel black and white checkerboard: a downscale that filters gives flat grey, one
    /// that picks pixels gives black and white.
    static func checkerboard() {
        var created: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_444YpCbCr10BiPlanarFullRange, attributes, &created)
        let board = created!
        CVPixelBufferLockBaseAddress(board, [])
        for plane in 0..<2 {
            let base = CVPixelBufferGetBaseAddressOfPlane(board, plane)!
            let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(board, plane)
            for row in 0..<height {
                let samples = (base + row * rowBytes).assumingMemoryBound(to: UInt16.self)
                for column in 0..<(rowBytes / 2) {
                    samples[column] = plane == 0 ? UInt16(((row + column) % 2 == 0 ? 1023 : 0) << 6) : UInt16(512 << 6)
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(board, [])
        ColourTags.screenCaptureTenBit.apply(to: board)
        nonisolated(unsafe) let made = board
        let image = FramePreview.image(of: CVReadOnlyPixelBuffer(unsafeBuffer: made))!
        let data = image.dataProvider!.data! as Data
        var values: [Int] = []
        for row in stride(from: 10, to: image.height - 10, by: 7) {
            for column in stride(from: 10, to: image.width - 10, by: 7) {
                values.append(Int(data[row * image.bytesPerRow + column * 4 + 1]))
            }
        }
        print("checkerboard \(width)x\(height) -> \(image.width)x\(image.height): \(values.count) pixels, min \(values.min()!), max \(values.max()!)")
    }

    /// A frame of one Display P3 colour, BT.601: full range for 10-bit, limited for 8-bit.
    nonisolated static func flat(_ red: Double, _ green: Double, _ blue: Double, format: OSType, width: Int, height: Int) -> CVPixelBuffer {
        var created: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(nil, width, height, format, attributes, &created)
        let buffer = created!
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let luma = 0.299 * red + 0.587 * green + 0.114 * blue
        let (blueDifference, redDifference) = ((blue - luma) / 1.772, (red - luma) / 1.402)
        let tenBit = format == kCVPixelFormatType_444YpCbCr10BiPlanarFullRange
        let codes: [[Double]] = tenBit
            ? [[luma * 1023], [512 + blueDifference * 1023, 512 + redDifference * 1023]]
            : [[16 + 219 * luma], [128 + 224 * blueDifference, 128 + 224 * redDifference]]
        for plane in 0..<2 {
            let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane)!
            let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
            let values = codes[plane].map { Int($0.rounded()) }
            for row in 0..<CVPixelBufferGetHeightOfPlane(buffer, plane) {
                let line = base + row * rowBytes
                if tenBit {
                    let samples = line.assumingMemoryBound(to: UInt16.self)
                    for column in 0..<(rowBytes / 2) { samples[column] = UInt16(values[column % values.count] << 6) }
                } else {
                    let samples = line.assumingMemoryBound(to: UInt8.self)
                    for column in 0..<rowBytes { samples[column] = UInt8(values[column % values.count]) }
                }
            }
        }
        return buffer
    }

    /// The middle pixel drawn into 8-bit Display P3.
    static func middle(of image: CGImage) -> String {
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        let offset = (image.height / 2 * image.width + image.width / 2) * 4
        return "\(bytes[offset]), \(bytes[offset + 1]), \(bytes[offset + 2])"
    }

    /// A frame with a gradient and a band of fine detail that moves with `index`, so each
    /// compressed frame has something to say.
    nonisolated static func frame(_ index: Int, format: OSType) -> CVPixelBuffer {
        var created: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(nil, width, height, format, attributes, &created)
        let buffer = created!
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let tenBit = format == kCVPixelFormatType_444YpCbCr10BiPlanarFullRange
        let band = (index * 97) % height
        for plane in 0..<2 {
            let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane)!
            let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
            for row in 0..<CVPixelBufferGetHeightOfPlane(buffer, plane) {
                let line = base + row * rowBytes
                let detailed = abs(row - band) < 120
                if tenBit {
                    let samples = line.assumingMemoryBound(to: UInt16.self)
                    for column in 0..<(rowBytes / 2) {
                        let value = detailed && plane == 0 ? ((column ^ row) & 8) * 100 : (column / 8 + row / 4 + plane * 300) % 1024
                        samples[column] = UInt16(min(1023, value) << 6)
                    }
                } else {
                    let samples = line.assumingMemoryBound(to: UInt8.self)
                    for column in 0..<rowBytes {
                        let value = detailed && plane == 0 ? 16 + ((column ^ row) & 8) * 27 : 16 + (column / 8 + row / 4 + plane * 90) % 200
                        samples[column] = UInt8(min(235, value))
                    }
                }
            }
        }
        return buffer
    }

    static func name(_ format: OSType) -> String {
        format == kCVPixelFormatType_444YpCbCr10BiPlanarFullRange ? "xf44" : "420v"
    }

    static func milliseconds(_ work: () -> Void) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        work()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
    }

    static func asyncMilliseconds(_ work: () async throws -> Void) async throws -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        try await work()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
    }

    static func summary(_ times: [Double]) -> String {
        let sorted = times.sorted()
        return String(format: "median %.1f ms, min %.1f, max %.1f (%d runs)",
                      sorted[sorted.count / 2], sorted.first!, sorted.last!, sorted.count)
    }
}
