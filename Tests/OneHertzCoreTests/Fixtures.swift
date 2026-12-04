import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
@testable import OneHertzCore

/// Synthetic frames and read-back helpers. Tests never capture the screen and never delete:
/// each test writes into its own new folder under the system temporary directory.
enum Fixtures {
    static let width = 640
    static let height = 360

    static func newFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("onehertz-tests").appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A frame in the pixel format `profile` captures in, with a pattern that moves with `index`.
    static func frame(_ index: Int, for profile: MasterProfile,
                      width: Int = Fixtures.width, height: Int = Fixtures.height) -> CVPixelBuffer {
        var created: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(nil, width, height, profile.pixelFormat, attributes, &created)
        let buffer = created!
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let tenBit = profile.pixelFormat == kCVPixelFormatType_444YpCbCr10BiPlanarFullRange
        for plane in 0..<2 {
            let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane)!
            let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
            let rows = CVPixelBufferGetHeightOfPlane(buffer, plane)
            for row in 0..<rows {
                let line = base + row * rowBytes
                if tenBit {
                    let values = line.assumingMemoryBound(to: UInt16.self)
                    for column in 0..<(rowBytes / 2) {
                        values[column] = UInt16(((column + row + index * 37 + plane * 300) % 1024) << 6)
                    }
                } else {
                    let values = line.assumingMemoryBound(to: UInt8.self)
                    for column in 0..<rowBytes {
                        values[column] = UInt8(16 + (column + row + index * 37 + plane * 90) % 200)
                    }
                }
            }
        }
        return buffer
    }

    /// A frame of one colour, given as Display P3 R'G'B' (0 to 1, on the sRGB curve) and
    /// stored the way the capture stores it: BT.601 matrix, full range for the 10-bit
    /// formats. The 8-bit format is limited range.
    static func flat(red: Double, green: Double, blue: Double, for profile: MasterProfile,
                     width: Int = Fixtures.width, height: Int = Fixtures.height) -> CVPixelBuffer {
        var created: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(nil, width, height, profile.pixelFormat, attributes, &created)
        let buffer = created!
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let luma = 0.299 * red + 0.587 * green + 0.114 * blue
        let (blueDifference, redDifference) = ((blue - luma) / 1.772, (red - luma) / 1.402)
        let tenBit = profile.pixelFormat == kCVPixelFormatType_444YpCbCr10BiPlanarFullRange
        // Plane 0 holds luma; plane 1 holds the two colour differences, interleaved.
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

    /// Writes a master with one frame at each of `times` (seconds) and returns its URL.
    /// With `closed` false the master is what a quit mid-recording leaves: the fragments
    /// that had reached the disk and no more.
    /// `picture` makes the frame at an index; without it the moving pattern of `frame` is used.
    @discardableResult
    static func master(at times: [Double], in folder: URL, profile: MasterProfile = bestProfile,
                       keyFrameInterval: Int = 60, width: Int = Fixtures.width, height: Int = Fixtures.height,
                       picture: ((Int) -> sending CVPixelBuffer)? = nil, closed: Bool = true) async throws -> URL {
        let url = folder.appendingPathComponent("master.mov")
        // An unclosed master is a copy of a live writer's file, taken once the writer has
        // gone quiet, and the writer is then finished in its own folder. A writer let go of
        // unfinished keeps putting fragments on disk for a while: a test that read its file
        // saw it change underneath, and a reader on it could wait for ever, which hung CI
        // (research/2026-12-04/test-hang).
        let written = closed ? url : try newFolder().appendingPathComponent("master.mov")
        try await encoders.run {
            let writer = try MasterWriter(url: written, settings: .init(
                width: width, height: height, profile: profile, keyFrameInterval: keyFrameInterval))
            for (index, seconds) in times.enumerated() {
                let time = CMTime(seconds: seconds, preferredTimescale: MasterWriter.timeScale)
                var appended = false
                for _ in 0..<2000 where !appended {
                    if let picture {
                        appended = try writer.append(picture(index), at: time)
                    } else {
                        appended = try writer.append(frame(index, for: profile, width: width, height: height), at: time)
                    }
                    if !appended { try await Task.sleep(for: .milliseconds(2)) }
                }
                guard appended else { throw OneHertzError.writerFailed("fixture frame \(index) was never accepted") }
            }
            if !closed {
                try await settled(written).write(to: url, options: .withoutOverwriting)
            }
            try await writer.finish()
        }
        return url
    }

    /// The bytes of a file a live writer is filling, once it has stopped growing for a
    /// quarter of a second: the fragments flushed so far.
    static func settled(_ url: URL) async throws -> Data {
        func size() -> Int { (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0 }
        var (last, still) = (-1, 0)
        for _ in 0..<400 where still < 5 {
            try await Task.sleep(for: .milliseconds(50))
            still = size() == last && last > 10_000 ? still + 1 : 0
            last = size()
        }
        guard still >= 5 else { throw OneHertzError.writerFailed("the fixture's file never settled (\(last) bytes)") }
        return try Data(contentsOf: url)
    }

    /// Tests run side by side and nearly every one writes a master. The Mac's hardware
    /// encoders serve 32 sessions between them; past that a writer refuses its settings.
    private static let encoders = Gate(atOnce: 4)

    static let bestProfile = MasterProfile.best(width: width, height: height)

    /// Every profile the recorder could choose on this machine: what the hardware encoder
    /// reports, plus the Main fallback.
    static let profiles: [MasterProfile] = {
        let supported = MasterProfile.supported(width: width, height: height)
        return MasterProfile.allCases.filter { supported.contains($0) || $0 == .main }
    }()

    struct Sample: Equatable, Sendable {
        var time: CMTime
        var duration: CMTime
        var payload: Data
        /// A keyframe: decoding can start here. Every other frame needs the frames before it.
        var sync: Bool
    }

    /// Every compressed frame of a movie's video track, in file order, without decoding.
    static func samples(of url: URL) async throws -> (samples: [Sample], format: CMFormatDescription, frameRate: Float) {
        let asset = AVURLAsset(url: url)
        let track = try await asset.loadTracks(withMediaType: .video).first!
        let format = try await track.load(.formatDescriptions).first!
        let frameRate = try await track.load(.nominalFrameRate)
        let samples = try await withTaskExecutorPreference(BlockingExecutor.shared) {
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            let provider = reader.outputProvider(for: output)
            try reader.start()

            var samples: [Sample] = []
            while let buffer = try await provider.next() {
                guard buffer.sampleCount == 1, case .dataBuffer(let block) = buffer.content else { continue }
                var payload = Data(count: block.count)
                payload.withUnsafeMutableBytes { bytes in
                    guard let destination = bytes.baseAddress else { return }
                    block.withUnsafeBlockBuffer { raw in
                        _ = CMBlockBufferCopyDataBytes(raw, atOffset: 0, dataLength: bytes.count, destination: destination)
                    }
                }
                let sync = CMReadySampleBuffer<CMReadOnlyDataBlockBuffer>(buffer)
                    .map { !$0.sampleProperties[0].attachments.isNotSync } ?? true
                samples.append(Sample(time: buffer.presentationTimeStamp, duration: buffer.duration,
                                      payload: payload, sync: sync))
            }
            return samples
        }
        return (samples, format, frameRate)
    }

    /// The decoded picture a movie shows at `time`, as BGRA bytes. With `seeking` the read
    /// starts at `time`, as a player's scrubber does; without it every frame from the start is
    /// decoded on the way there. `nil` if no frame sits at exactly `time`.
    static func picture(of url: URL, at time: CMTime, seeking: Bool) async throws -> Data? {
        let asset = AVURLAsset(url: url)
        let track = try await asset.loadTracks(withMediaType: .video).first!
        return try await withTaskExecutorPreference(BlockingExecutor.shared) {
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            ])
            if seeking { reader.timeRange = CMTimeRange(start: time, duration: .positiveInfinity) }
            let provider = reader.outputProvider(for: output)
            try reader.start()

            while let buffer = try await provider.next() {
                guard buffer.presentationTimeStamp == time, case .pixelBuffer(let pixels) = buffer.content else { continue }
                return pixels.withUnsafeBuffer { raw in
                    CVPixelBufferLockBaseAddress(raw, .readOnly)
                    defer { CVPixelBufferUnlockBaseAddress(raw, .readOnly) }
                    let rowBytes = CVPixelBufferGetBytesPerRow(raw)
                    let rows = CVPixelBufferGetHeight(raw)
                    let visible = CVPixelBufferGetWidth(raw) * 4
                    guard let base = CVPixelBufferGetBaseAddress(raw) else { return Data() }
                    // Row by row: the padding after each row is not part of the picture.
                    var picture = Data(capacity: rows * visible)
                    for row in 0..<rows {
                        picture.append(Data(bytes: base + row * rowBytes, count: visible))
                    }
                    return picture
                }
            }
            return nil
        }
    }

    /// One decoded frame of a movie: the mean of each channel over the middle of the picture.
    struct Picture: Sendable {
        var time: CMTime
        var width: Int
        var height: Int
        var pixelFormat: OSType
        var luma: Double
        var blueDifference: Double
        var redDifference: Double
    }

    /// Every frame of an 8-bit 4:2:0 movie, decoded in the format the decoder itself chooses.
    static func pictures(of url: URL) async throws -> [Picture] {
        let asset = AVURLAsset(url: url)
        let track = try await asset.loadTracks(withMediaType: .video).first!
        return try await withTaskExecutorPreference(BlockingExecutor.shared) {
            let reader = try AVAssetReader(asset: asset)
            // Decoded, with no pixel format asked for: the decoder's own.
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            ])
            let provider = reader.outputProvider(for: output)
            try reader.start()

            var pictures: [Picture] = []
            while let buffer = try await provider.next() {
                guard case .pixelBuffer(let pixels) = buffer.content else { continue }
                let picture = pixels.withUnsafeBuffer { raw in
                    CVPixelBufferLockBaseAddress(raw, .readOnly)
                    defer { CVPixelBufferUnlockBaseAddress(raw, .readOnly) }
                    var picture = Picture(
                        time: buffer.presentationTimeStamp, width: CVPixelBufferGetWidth(raw),
                        height: CVPixelBufferGetHeight(raw), pixelFormat: CVPixelBufferGetPixelFormatType(raw),
                        luma: 0, blueDifference: 0, redDifference: 0)
                    guard CVPixelBufferGetPlaneCount(raw) == 2,
                          let lumaBase = CVPixelBufferGetBaseAddressOfPlane(raw, 0),
                          let colourBase = CVPixelBufferGetBaseAddressOfPlane(raw, 1)
                    else { return picture }
                    /// The mean of every `step`th byte from `offset`, over the middle half of a plane.
                    func mean(_ base: UnsafeRawPointer, plane: Int, step: Int, offset: Int) -> Double {
                        let rows = CVPixelBufferGetHeightOfPlane(raw, plane)
                        let columns = CVPixelBufferGetWidthOfPlane(raw, plane)
                        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(raw, plane)
                        var (sum, count) = (0, 0)
                        for row in (rows / 4)..<(rows * 3 / 4) {
                            for column in (columns / 4)..<(columns * 3 / 4) {
                                sum += Int(base.load(fromByteOffset: row * rowBytes + column * step + offset, as: UInt8.self))
                                count += 1
                            }
                        }
                        return count > 0 ? Double(sum) / Double(count) : 0
                    }
                    picture.luma = mean(lumaBase, plane: 0, step: 1, offset: 0)
                    picture.blueDifference = mean(colourBase, plane: 1, step: 2, offset: 0)
                    picture.redDifference = mean(colourBase, plane: 1, step: 2, offset: 1)
                    return picture
                }
                pictures.append(picture)
            }
            return pictures
        }
    }
}
