import AVFoundation
import CoreMedia
import CoreVideo

/// Writes captured frames into the master movie: hardware HEVC at the capture's own size, on a
/// real-time timeline (each frame sits at its capture time), fragmented so a killed recording
/// keeps everything up to the last few seconds.
///
/// Not thread-safe: call every method from one queue.
public final class MasterWriter: @unchecked Sendable {
    public struct Settings: Sendable {
        public var width: Int
        public var height: Int
        public var profile: MasterProfile
        /// 0…1. 0.75 measured about 60 KB per 5K frame; above 0.9 costs bytes for no visible gain.
        public var quality: Double
        public var keyFrameInterval: Int
        /// Seconds of capture a kill can cost. The first fragment lands after one second.
        public var fragmentSeconds: Double

        public init(width: Int, height: Int, profile: MasterProfile, quality: Double = 0.75,
                    keyFrameInterval: Int = 60, fragmentSeconds: Double = 5) {
            self.width = width
            self.height = height
            self.profile = profile
            self.quality = quality
            self.keyFrameInterval = keyFrameInterval
            self.fragmentSeconds = fragmentSeconds
        }
    }

    /// Fine enough for one frame a second, and coarse enough that 32-bit durations in the
    /// movie header last 82 days. Playback copies choose their own time scale.
    public static let timeScale: CMTimeScale = 600

    public let url: URL
    public let settings: Settings
    public private(set) var frameCount = 0
    public private(set) var lastTime = CMTime.invalid

    private let writer: AVAssetWriter
    private let receiver: AVAssetWriterInput.PixelBufferReceiver

    /// Fails if anything already exists at `url`.
    public init(url: URL, settings: Settings) throws {
        guard !FileManager.default.fileExists(atPath: url.path) else {
            throw OneHertzError.outputExists(url.path)
        }
        self.url = url
        self.settings = settings

        var output: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: settings.width,
            AVVideoHeightKey: settings.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoProfileLevelKey: settings.profile.rawValue,
                AVVideoQualityKey: settings.quality,
                AVVideoMaxKeyFrameIntervalKey: settings.keyFrameInterval,
                AVVideoAllowFrameReorderingKey: false,
            ] as [String: Any],
        ]
        if let tags = settings.profile.colourTags {
            output[AVVideoColorPropertiesKey] = [
                AVVideoColorPrimariesKey: tags.primaries,
                AVVideoTransferFunctionKey: tags.transfer,
                AVVideoYCbCrMatrixKey: tags.matrix,
            ]
        }

        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        guard writer.canApply(outputSettings: output, forMediaType: .video) else {
            throw OneHertzError.writerFailed("the encoder settings were refused for \(settings.profile.rawValue)")
        }
        writer.movieTimeScale = Self.timeScale
        writer.movieFragmentInterval = CMTime(seconds: settings.fragmentSeconds, preferredTimescale: Self.timeScale)
        writer.initialMovieFragmentInterval = CMTime(value: 1, timescale: 1)

        let input = try Guarded.run("setting up the encoder") { AVAssetWriterInput(mediaType: .video, outputSettings: output) }
        input.mediaTimeScale = Self.timeScale
        receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: nil)

        do {
            try writer.start()
        } catch {
            throw OneHertzError.writerFailed(error.localizedDescription)
        }
        writer.startSession(atSourceTime: .zero)
    }

    /// Appends one frame at `time` (seconds since the recording started).
    /// Returns false when the frame was dropped: its time did not advance, or the encoder was not ready.
    @discardableResult
    public func append(_ buffer: sending CVPixelBuffer, at time: CMTime) throws -> Bool {
        // Check status and time before tagging so a rejected call never touches the buffer.
        let scaled = CMTimeConvertScale(time, timescale: Self.timeScale, method: .default)
        guard writer.status == .writing else { throw failure() }
        if lastTime.isValid, scaled <= lastTime { return false }
        settings.profile.colourTags?.apply(to: buffer)
        return try append(CVReadOnlyPixelBuffer(unsafeBuffer: buffer), at: scaled)
    }

    /// Appends an already-tagged read-only frame at `time`.
    @discardableResult
    func append(_ buffer: CVReadOnlyPixelBuffer, at time: CMTime) throws -> Bool {
        let time = CMTimeConvertScale(time, timescale: Self.timeScale, method: .default)
        // A writer that failed in the background (disk full, volume gone) reports "not ready"
        // from then on. Without this check that looks like dropped frames, for hours.
        guard writer.status == .writing else { throw failure() }
        if lastTime.isValid, time <= lastTime { return false }
        let appended: Bool
        do {
            appended = try receiver.appendImmediately(buffer, with: time)
        } catch {
            throw failure()
        }
        guard appended else { return false }
        lastTime = time
        frameCount += 1
        return true
    }

    /// Closes the movie. The last frame is given one second, like every other frame.
    public func finish() async throws {
        guard writer.status == .writing else { throw failure() }
        receiver.finish()
        if lastTime.isValid {
            writer.endSession(atSourceTime: lastTime + CMTime(value: 1, timescale: 1))
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw failure() }
    }

    private func failure() -> OneHertzError {
        .writerFailed("\(writer.error?.localizedDescription ?? "status \(writer.status.rawValue)") (\(url.path))")
    }
}
