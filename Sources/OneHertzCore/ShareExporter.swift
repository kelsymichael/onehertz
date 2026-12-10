import AVFoundation
import CoreMedia
import CoreVideo

/// Makes a small copy of a master for sharing: the frames are decoded, scaled down and
/// encoded again as H.264 in an `.mp4`, which plays everywhere and is a small fraction of the
/// master's size (research/2026-11-30/share-export).
///
/// The copy is always 60 fps, under the 85 fps at which Apple's players start to treat a
/// movie as a slow-motion clip. Because this path decodes, speed is a frame step: 60x keeps
/// every captured frame, 120x every second one, and so on.
///
/// It leaves out time away (`TimeAway`) and holds a darkened frame marked "+26 min" for a
/// second where each long gap was.
public enum ShareExporter {
    /// Frames per second of every share copy.
    public static let framesPerSecond = 60
    /// A keyframe at least this often, so a player can start anywhere within two seconds.
    public static let keyFrameInterval = 2 * framesPerSecond

    /// How many times faster than the recording a copy plays.
    public enum Speed: Int, CaseIterable, Sendable, Codable {
        case x60 = 60
        case x120 = 120
        case x240 = 240
        case x480 = 480

        /// One frame is kept out of this many.
        public var frameStep: Int { rawValue / ShareExporter.framesPerSecond }

        /// Frames in a copy of a master that holds `masterFrames`.
        public func frames(from masterFrames: Int) -> Int {
            masterFrames <= 0 ? 0 : (masterFrames + frameStep - 1) / frameStep
        }
    }

    public struct Preset: Sendable, Equatable {
        /// Height of the copy in pixels. A master that is smaller keeps its own size.
        public var height: Int
        /// 0…1 for the hardware H.264 encoder. 0.56 measured about 9 MB per recorded hour
        /// on a real session at 1080p.
        public var quality: Double
        public var speed: Speed

        public init(height: Int = 1080, quality: Double = 0.56, speed: Speed = .x60) {
            self.height = height
            self.quality = quality
            self.speed = speed
        }

        public static let heights = 180...2160
    }

    public struct Result: Sendable, Equatable {
        /// Frames in the copy, holds included.
        public let frames: Int
        /// Frames read from the master.
        public let masterFrames: Int
        /// Master frames left out as time away.
        public let skippedFrames: Int
        /// Gaps marked with a hold.
        public let holds: Int
        public let seconds: Double
        public let width: Int
        public let height: Int
        public let bytes: Int
    }

    /// What every share copy says about its colour: BT.709 primaries and matrix, the sRGB
    /// curve, limited range. The master is Display P3 with a BT.601 matrix at full range;
    /// with these set on the writer, AVFoundation converts the pixels instead of relabelling
    /// them (relabelled, saturated colours are up to 26 levels off).
    static let colour = ColourTags(
        primaries: AVVideoColorPrimaries_ITU_R_709_2,
        transfer: AVVideoTransferFunction_IEC_sRGB,
        matrix: AVVideoYCbCrMatrix_ITU_R_709_2)

    /// The size of a copy `height` pixels tall from a master of this size: the master's
    /// shape, even numbers, never larger than the master.
    static func size(masterWidth: Int, masterHeight: Int, height: Int) -> (width: Int, height: Int) {
        guard masterWidth > 0, masterHeight > 0 else { return (2, 2) }
        let tall = max(2, min(height, masterHeight) / 2 * 2)
        let wide = (Double(masterWidth) * Double(tall) / Double(masterHeight) / 2).rounded() * 2
        return (max(2, Int(wide)), tall)
    }

    static func settings(width: Int, height: Int, quality: Double) -> [String: Any] {
        [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoScalingModeKey: AVVideoScalingModeResize,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: colour.primaries,
                AVVideoTransferFunctionKey: colour.transfer,
                AVVideoYCbCrMatrixKey: colour.matrix,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoQualityKey: quality,
                AVVideoMaxKeyFrameIntervalKey: keyFrameInterval,
                AVVideoAllowFrameReorderingKey: false,
                // Without the rate the encoder picks a level for 30 fps: 4.0 at 1080p,
                // where 60 fps needs 4.2, and a strict decoder may go by the level.
                AVVideoExpectedSourceFrameRateKey: framesPerSecond,
            ] as [String: Any],
        ]
    }

    /// Share copies encoded at once in this process; more wait their turn. The Mac's H.264
    /// encoder serves 32 sessions (measured on an M5 Pro). Past that the writer refuses the
    /// settings, and now and then raised its uncatchable exception between being asked and
    /// being used (research/2026-11-30/share-export). Two also keeps a 5K decode per copy
    /// from taking every core.
    static let atOnce = 2
    private static let gate = Gate(atOnce: atOnce)

    private static func incomplete(_ writer: AVAssetWriter, _ output: URL, _ stop: Feed.Stop? = nil) -> OneHertzError {
        let why = if case .stalled(let limit) = stop {
            "the encoder took no frame for \(limit.components.seconds) s (\(writer.error?.localizedDescription ?? "writer status \(writer.status.rawValue)"))"
        } else {
            writer.error?.localizedDescription ?? "status \(writer.status.rawValue)"
        }
        return .writerFailed("\(why); an incomplete, unplayable copy was left at \(output.path)")
    }

    /// Every share copy's description says how much time away it left out, with these words.
    /// A copy without them is from before copies left anything out and is not played again.
    /// (An MPEG-4 file keeps a description; it drops QuickTime metadata keys.)
    static let timeAwayMarker = "time away left out"

    /// `skippedFrames` nil: a copy made to keep every frame, which the app does not play in
    /// place of one that leaves time away out.
    static func description(skippedFrames: Int?) -> String {
        guard let skippedFrames else { return "OneHertz time-lapse, every frame kept" }
        return "OneHertz time-lapse, \(timeAwayMarker): \(skippedFrames) s"
    }

    /// Frames in a copy at `speed` of a master of `masterFrames` frames that leaves out `away`.
    public static func frames(from masterFrames: Int, speed: Speed, away: TimeAway = .none) -> Int {
        let kept = away.keptFrames(of: masterFrames)
        let holds = away.marked.filter { $0.lowerBound < masterFrames }.count
        let copy = speed.frames(from: kept) + holds * HoldFrame.frames
        return masterFrames > 0 ? max(copy, 1) : 0
    }

    /// One recording that goes into a copy: its master, and what to leave out of it.
    public struct Source: Sendable, Equatable {
        public var master: URL
        public var away: TimeAway

        public init(master: URL, away: TimeAway = .none) {
            self.master = master
            self.away = away
        }
    }

    /// Frames in one copy at `speed` of several masters, each a count of frames and its time
    /// away. The frame step runs across the joins, so the whole plays at one speed.
    public static func frames(from clips: [(masterFrames: Int, away: TimeAway)], speed: Speed) -> Int {
        let kept = clips.reduce(0) { $0 + $1.away.keptFrames(of: $1.masterFrames) }
        let holds = clips.reduce(0) { total, clip in total + clip.away.marked.filter { $0.lowerBound < clip.masterFrames }.count }
        let copy = speed.frames(from: kept) + holds * HoldFrame.frames
        return clips.contains { $0.masterFrames > 0 } ? max(copy, 1) : 0
    }

    /// Two shapes are the same when a picture of one fills the other to within this part of
    /// its width: the even sizes a copy is rounded to never differ by more.
    static let sameShape = 0.01

    static func isSameShape(_ a: (width: Int, height: Int), _ b: (width: Int, height: Int)) -> Bool {
        guard a.width > 0, a.height > 0, b.width > 0, b.height > 0 else { return false }
        let ratio = (Double(a.width) / Double(a.height)) / (Double(b.width) / Double(b.height))
        return abs(ratio - 1) <= sameShape
    }

    /// Fails if anything already exists at `output`, which must end in `.mp4`. `keepAll`
    /// keeps every frame whatever `away` says, and the copy says so.
    /// `progress` is called from another thread with the part done, 0 to 1, as it grows.
    public static func export(master: URL, to output: URL, preset: Preset = Preset(), away: TimeAway = .none,
                              keepAll: Bool = false,
                              progress: (@Sendable (Double) -> Void)? = nil) async throws -> Result {
        try await export(
            sources: [Source(master: master, away: away)], to: output, preset: preset, keepAll: keepAll, progress: progress)
    }

    /// One copy of several recordings, in the order given, as one movie: a straight cut at
    /// each join, one speed throughout (the frame step runs across the joins), each
    /// recording's time away left out and marked as in a copy of it alone. The copy has the
    /// first recording's shape; one of another shape is fitted inside it with black bars.
    /// The masters are only read. Fails if anything already exists at `output`.
    public static func export(sources: [Source], to output: URL, preset: Preset = Preset(), keepAll: Bool = false,
                              progress: (@Sendable (Double) -> Void)? = nil) async throws -> Result {
        guard !sources.isEmpty else { throw OneHertzError.invalidShareSettings("there is no recording to copy.") }
        guard Preset.heights.contains(preset.height) else {
            throw OneHertzError.invalidShareSettings("\(preset.height) is not a usable height. Use \(Preset.heights.lowerBound) to \(Preset.heights.upperBound).")
        }
        guard (0...1).contains(preset.quality) else {
            throw OneHertzError.invalidShareSettings("\(preset.quality) is not a usable quality. Use 0 to 1.")
        }
        guard output.pathExtension.lowercased() == "mp4" else {
            throw OneHertzError.invalidShareSettings("a share copy is an MPEG-4 movie; give it a name that ends in .mp4, not \(output.lastPathComponent).")
        }
        guard !FileManager.default.fileExists(atPath: output.path) else {
            throw OneHertzError.outputExists(output.path)
        }

        struct Opened {
            let master: URL
            let asset: AVURLAsset
            let track: AVAssetTrack
            let size: (width: Int, height: Int)
            let length: Double
            let away: TimeAway
        }
        var opened: [Opened] = []
        for source in sources {
            let asset = AVURLAsset(url: source.master)
            guard let track = try await asset.loadTracks(withMediaType: .video).first,
                  let format = try await track.load(.formatDescriptions).first
            else { throw OneHertzError.noVideoTrack(source.master.path) }
            let dimensions = CMVideoFormatDescriptionGetDimensions(format)
            opened.append(Opened(
                master: source.master, asset: asset, track: track, size: (Int(dimensions.width), Int(dimensions.height)),
                length: try await track.load(.timeRange).duration.seconds, away: keepAll ? .none : source.away))
        }
        let clips = opened
        let size = size(masterWidth: clips[0].size.width, masterHeight: clips[0].size.height, height: preset.height)
        // A recording of another shape is fitted inside the first one's, with bars. With one
        // shape throughout the picture is stretched the last pixel to the copy's even size.
        let fits = clips.contains { !isSameShape($0.size, clips[0].size) }

        return try await gate.run { try await withTaskExecutorPreference(BlockingExecutor.shared) {
            // Asked again: another copy may have taken the name while this one waited its turn.
            guard !FileManager.default.fileExists(atPath: output.path) else {
                throw OneHertzError.outputExists(output.path)
            }
            var settings = settings(width: size.width, height: size.height, quality: preset.quality)
            if fits { settings[AVVideoScalingModeKey] = AVVideoScalingModeResizeAspect }
            let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
            let marker = AVMutableMetadataItem()
            marker.identifier = .commonIdentifierDescription
            let lengths = clips.map { Int($0.length.isFinite ? $0.length.rounded() : 0) }
            let left = zip(clips, lengths).reduce(0) { $0 + $1.1 - $1.0.away.keptFrames(of: $1.1) }
            marker.value = description(skippedFrames: keepAll ? nil : left) as NSString
            writer.metadata = [marker]
            // An input made with settings the writer refuses raises an Objective-C exception,
            // so ask first. It has also raised between being asked and being used, so the
            // input is made under `Guarded`: a failed copy, not the end of the app.
            guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
                throw OneHertzError.writerFailed("the H.264 encoder refused \(size.width)×\(size.height); it is busy, or the size is beyond it")
            }
            // 256 ticks per frame, as in a re-timed copy.
            let ticks: Int64 = 256
            let scale = CMTimeScale(Int64(framesPerSecond) * ticks)
            writer.movieTimeScale = scale
            let input = try Guarded.run("setting up the H.264 encoder") { AVAssetWriterInput(mediaType: .video, outputSettings: settings) }
            input.mediaTimeScale = scale
            let receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: nil)

            let step = preset.speed.frameStep
            // A master's timeline is real time and holds one frame a second.
            let expected = max(1, clips.reduce(0.0) { $0 + ($1.length.isFinite ? $1.length : 0) })
            var readInAll = 0
            var written: Int64 = 0
            var reported = -1
            var kept = 0
            var skipped = 0
            var holds = 0
            var isStarted = false
            var last: CVReadOnlyPixelBuffer?
            func write(_ frame: CVReadOnlyPixelBuffer) async throws {
                let time = CMTime(value: written * ticks, timescale: scale)
                do {
                    try await Feed.append(isWriting: { writer.status == .writing }) { try receiver.appendImmediately(frame, with: time) }
                } catch let stop as Feed.Stop {
                    throw incomplete(writer, output, stop)
                } catch {
                    throw incomplete(writer, output)
                }
                written += 1
            }
            // Where a long gap starts, a second of the frame before it, darkened and marked.
            func hold(_ frame: CVReadOnlyPixelBuffer, skipping frames: Int) async throws {
                let still = try frame.withUnsafeBuffer { try HoldFrame.make(from: $0, label: HoldFrame.label(seconds: frames)) }
                for _ in 0..<HoldFrame.frames { try await write(still) }
                holds += 1
            }

            for clip in clips {
                let reader = try AVAssetReader(asset: clip.asset)
                // Limited-range 4:2:0, which is what the copy stores. Handing the encoder the
                // master's own full-range 4:4:4 buffers makes a full-range file that players
                // show with crushed blacks.
                let frames = AVAssetReaderTrackOutput(track: clip.track, outputSettings: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                ])
                let provider = reader.outputProvider(for: frames)
                do {
                    try reader.start()
                } catch {
                    throw OneHertzError.readerFailed(error.localizedDescription)
                }
                func nextFrame() async throws -> CVReadOnlyPixelBuffer? {
                    while let sample = try await provider.next() {
                        if case .pixelBuffer(let pixels) = sample.content { return pixels }
                    }
                    return nil
                }
                // Nothing is written for a master without a frame: read one before the writer
                // makes its file.
                let first: CVReadOnlyPixelBuffer?
                do {
                    first = try await nextFrame()
                } catch {
                    throw OneHertzError.readerFailed(
                        isStarted ? "\(error.localizedDescription); an incomplete, unplayable copy was left at \(output.path)" : error.localizedDescription)
                }
                guard var pixels = first else {
                    let why = reader.error?.localizedDescription ?? "\(clip.master.path) holds no frames"
                    throw OneHertzError.readerFailed(isStarted ? "\(why); an incomplete, unplayable copy was left at \(output.path)" : why)
                }
                if !isStarted {
                    do {
                        try writer.start()
                    } catch {
                        throw OneHertzError.writerFailed(error.localizedDescription)
                    }
                    writer.startSession(atSourceTime: .zero)
                    isStarted = true
                }

                let spans = clip.away.spans
                var span = 0
                var read = 0
                var previous: CVReadOnlyPixelBuffer?
                // A gap at the very start is marked with the first frame after it.
                var pendingHold: Int?
                while true {
                    while span < spans.count, spans[span].upperBound <= read { span += 1 }
                    if span < spans.count, spans[span].contains(read) {
                        let gap = spans[span]
                        if read == gap.lowerBound, gap.count >= TimeAway.minimumFrames {
                            if let previous {
                                try await hold(previous, skipping: gap.count)
                            } else {
                                pendingHold = gap.count
                            }
                        }
                        skipped += 1
                        previous = nil
                    } else {
                        if let frames = pendingHold {
                            try await hold(pixels, skipping: frames)
                            pendingHold = nil
                        }
                        if kept % step == 0 { try await write(pixels) }
                        kept += 1
                        previous = pixels
                    }
                    read += 1
                    readInAll += 1
                    if let progress {
                        let percent = min(99, Int(Double(readInAll) / expected * 100))
                        if percent > reported {
                            reported = percent
                            progress(Double(percent) / 100)
                        }
                    }
                    let next: CVReadOnlyPixelBuffer?
                    do {
                        next = try await nextFrame()
                    } catch {
                        throw OneHertzError.readerFailed("\(error.localizedDescription); an incomplete, unplayable copy was left at \(output.path)")
                    }
                    guard let next else { break }
                    pixels = next
                }
                guard reader.status == .completed else {
                    throw OneHertzError.readerFailed("\(reader.error?.localizedDescription ?? "status \(reader.status.rawValue)"); an incomplete, unplayable copy was left at \(output.path)")
                }
                // Everything was away: the recording's part of the copy is the hold alone.
                if let frames = pendingHold { try await hold(pixels, skipping: frames) }
                last = pixels
            }
            // Everything was cut without a mark: the copy still has a frame.
            if written == 0, let last { try await write(last) }

            receiver.finish()
            writer.endSession(atSourceTime: CMTime(value: written * ticks, timescale: scale))
            await writer.finishWriting()
            guard writer.status == .completed else { throw incomplete(writer, output) }
            progress?(1)
            let bytes = (try? FileManager.default.attributesOfItem(atPath: output.path)[.size] as? Int) ?? 0
            return Result(frames: Int(written), masterFrames: readInAll, skippedFrames: skipped, holds: holds,
                          seconds: Double(written) / Double(framesPerSecond),
                          width: size.width, height: size.height, bytes: bytes)
        } }
    }
}
