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
    static func frame(_ index: Int, for profile: MasterProfile) -> CVPixelBuffer {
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

    /// Writes a master with one frame at each of `times` (seconds) and returns its URL.
    @discardableResult
    static func master(at times: [Double], in folder: URL, profile: MasterProfile = bestProfile) async throws -> URL {
        let url = folder.appendingPathComponent("master.mov")
        let writer = try MasterWriter(url: url, settings: .init(width: width, height: height, profile: profile))
        for (index, seconds) in times.enumerated() {
            let time = CMTime(seconds: seconds, preferredTimescale: MasterWriter.timeScale)
            var appended = false
            for _ in 0..<2000 where !appended {
                appended = try writer.append(frame(index, for: profile), at: time)
                if !appended { try await Task.sleep(for: .milliseconds(2)) }
            }
            guard appended else { throw OneHertzError.writerFailed("fixture frame \(index) was never accepted") }
        }
        try await writer.finish()
        return url
    }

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
                samples.append(Sample(time: buffer.presentationTimeStamp, duration: buffer.duration, payload: payload))
            }
            return samples
        }
        return (samples, format, frameRate)
    }
}
