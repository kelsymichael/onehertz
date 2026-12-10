import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit

/// The newest captured frame, held until the next tick writes it.
struct LatestFrame<Frame> {
    private(set) var frame: Frame?
    /// True when `frame` arrived after the last `markWritten()`.
    private(set) var isFresh = false

    mutating func store(_ new: Frame) {
        frame = new
        isFresh = true
    }

    mutating func markWritten() {
        isFresh = false
    }
}

/// Records one display at its own pixel size, one frame per second, into a session folder.
///
/// The capture stream only delivers a frame when the screen changes, and on its own clock.
/// Where each tick lands on the master's timeline: the host clock's time since the first
/// tick. After a pause the next tick lands one second after the last frame written, so the
/// master keeps one evenly spaced frame per second and holds no gap, as across a sleep.
struct TickTimeline {
    private var origin: CMTime?

    /// The time of a tick at host time `now`; `last` is the last frame's time (invalid when
    /// there is none). The first tick after a start or a `rebase` fixes the origin.
    mutating func time(at now: CMTime, after last: CMTime) -> CMTime {
        if let origin { return now - origin }
        let start = last.isValid ? last + CMTime(value: 1, timescale: 1) : .zero
        origin = now - start
        return start
    }

    /// The recording was paused: the next tick follows the last frame by one second.
    mutating func rebase() { origin = nil }
}

/// So the stream never writes: it keeps the newest frame, and a one-second tick writes
/// whatever is newest, stamped with the tick's time. The master therefore has exactly one
/// frame per tick, evenly spaced, and a still screen repeats its last frame.
public final class ScreenRecorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    public struct Options: Sendable {
        /// The display to record. Nil records the main display.
        public var displayID: CGDirectDisplayID?
        /// The display's name as the person saw it ("Built-in Display"), kept in `session.json`
        /// as metadata only. Nil writes none. It can name a person's own device, so it stays in
        /// the recording's folder and never goes into anything shared.
        public var displayName: String?
        public var quality = 0.75
        public var showsCursor = true
        public var recordsContext = true
        /// Logs the front window's title with each frame's context. It stays in the recording's
        /// folder on this Mac; nothing shared carries it.
        public var logsWindowTitles = true

        public init() {}
    }

    /// Written to `session.json` when recording starts.
    public struct Session: Codable, Sendable, Equatable {
        public var version: String
        public var started: Date
        public var displayID: UInt32
        /// Nil in recordings made before it was kept, and when the caller gave none.
        public var displayName: String?
        public var width: Int
        public var height: Int
        public var scale: Double
        public var profile: MasterProfile
        public var quality: Double
        public var colour: String
    }

    /// Written to `summary.json` when the movie is closed.
    public struct Summary: Codable, Sendable, Equatable {
        public var frames: Int
        /// Frames repeated because the screen had not changed.
        public var repeatedFrames: Int
        /// Ticks the encoder could not take.
        public var droppedFrames: Int
        public var seconds: Double
        public var bytes: Int
        /// Why the capture stream stopped on its own, if it did.
        public var interruption: String?
    }

    /// How far a running recording has got.
    public struct Progress: Sendable, Equatable {
        public var frames = 0
        public var repeatedFrames = 0
        public var droppedFrames = 0

        public init() {}
    }

    /// Ticks in a row the encoder may refuse before the recording is treated as failed.
    static let refusalLimit = 10

    public let folder: SessionFolder
    public let options: Options

    private let queue = DispatchQueue(label: "onehertz.frames")
    // Everything below is touched only on `queue`.
    private var stream: SCStream?
    private var writer: MasterWriter?
    private var colourTags: ColourTags?
    private var context: ContextLog?
    private var ticker: DispatchSourceTimer?
    private var latest = LatestFrame<CVReadOnlyPixelBuffer>()
    /// Luma samples of the frame the last tick wrote, to measure how much the next fresh one
    /// changed. Not the frame itself: that would keep a second full-size surface out of the
    /// capture stream's pool.
    private var change = ScreenChange.Samples()
    /// True once `stop()` has begun: frames still arriving are not kept.
    private var isStopping = false
    /// True from `pause()` until `resume()` has a new stream: no stream, no ticks, the movie open.
    private var paused = false
    /// The stream `pause()` stopped. Held so that what it still reports (a late frame, the
    /// error a stopped stream was seen to send) is told apart from the stream in use.
    private var retired: SCStream?
    /// The master's pixel size: a stream opened by `resume()` must match it.
    private var size: (width: Int, height: Int)?
    private var timeline = TickTimeline()
    /// When `pause()` was called, and after `resume()` the seconds paused, for the log line
    /// of the next frame written.
    private var pausedAt: Date?
    private var pausedSeconds: Double?
    private var repeated = 0
    private var dropped = 0
    private var refusals = 0
    private var failure: String?
    private var interruption: String?
    private var onInterruption: (@Sendable (String) -> Void)?

    public init(folder: SessionFolder, options: Options = Options()) {
        self.folder = folder
        self.options = options
    }

    /// Starts capturing. `onInterruption` is called at most once if the recording cannot go
    /// on (display unplugged, permission withdrawn, the movie stopped accepting frames);
    /// call `stop()` afterwards to close the movie.
    @discardableResult
    public func start(onInterruption: (@Sendable (String) -> Void)? = nil) async throws -> Session {
        // Capture first: a start that fails here (no permission, no display) leaves no files.
        let capture = try await openStream()
        let (stream, id, width, height, scale, profile) = (capture.stream, capture.id, capture.width, capture.height, capture.scale, capture.profile)

        do {
            try folder.create()
            let writer = try MasterWriter(
                url: folder.master,
                settings: .init(width: width, height: height, profile: profile, quality: options.quality))
            let session = Session(
                version: OneHertz.version, started: Date(), displayID: id, displayName: options.displayName,
                width: width, height: height, scale: scale, profile: profile, quality: options.quality,
                colour: profile.colourTags.map { "\($0.primaries) / \($0.transfer) / \($0.matrix), full range" }
                    ?? "unverified: as tagged by the capture stream")
            try folder.writeNew(session, to: folder.session)
            let context = options.recordsContext ? try ContextLog(url: folder.context, titles: options.logsWindowTitles) : nil
            queue.sync {
                self.stream = stream
                self.size = (width, height)
                self.writer = writer
                self.context = context
                self.onInterruption = onInterruption
                // Frames that arrived while the files were being made are kept; start writing them.
                if latest.frame != nil, ticker == nil { startTicking() }
                // The stream may already have stopped on its own.
                if let reason = interruption { notify(reason) }
            }
            return session
        } catch {
            try? await stream.stopCapture()
            throw error
        }
    }

    private struct Capture {
        let stream: SCStream
        let id: CGDirectDisplayID
        let width: Int
        let height: Int
        let scale: Double
        let profile: MasterProfile
    }

    /// Starts a capture stream on the display, delivering to this recorder: at the start, and
    /// again at each `resume()`.
    private func openStream() async throws -> Capture {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let id = options.displayID ?? CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == id }) else {
            throw OneHertzError.displayUnavailable(id)
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let scale = Double(filter.pointPixelScale)
        // HEVC wants even dimensions.
        let width = Int((Double(filter.contentRect.width) * scale).rounded()) & ~1
        let height = Int((Double(filter.contentRect.height) * scale).rounded()) & ~1
        let profile = MasterProfile.best(width: width, height: height)

        let configuration = SCStreamConfiguration()
        configuration.width = width
        configuration.height = height
        configuration.pixelFormat = profile.pixelFormat
        configuration.colorSpaceName = CGColorSpace.displayP3
        configuration.showsCursor = options.showsCursor
        // Twice the tick rate, so every tick finds a frame at most half a second old.
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 2)
        configuration.queueDepth = 5

        queue.sync { if self.colourTags == nil { self.colourTags = profile.colourTags } }
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        return Capture(stream: stream, id: id, width: width, height: height, scale: scale, profile: profile)
    }

    // MARK: Pause

    /// True between `pause()` and a `resume()` that succeeded.
    public var isPaused: Bool { queue.sync { paused } }

    /// Stops capturing and keeps the movie open. Nothing is captured while paused: the
    /// capture stream is stopped, not ignored, so macOS shows no recording in progress.
    /// Frames written before the pause that are not yet in a fragment on disk (up to
    /// `fragmentSeconds`) stay in memory until the next fragment after `resume()` or `stop()`.
    /// Does nothing when already paused.
    public func pause() async throws {
        let stream: SCStream? = try queue.sync {
            guard writer != nil, !isStopping, failure == nil, interruption == nil else {
                throw OneHertzError.writerFailed("the recorder was not running")
            }
            guard !paused else { return nil }
            paused = true
            pausedAt = Date()
            ticker?.cancel()
            ticker = nil
            let stream = self.stream
            self.stream = nil
            retired = stream
            releaseFrames()
            return stream
        }
        try? await stream?.stopCapture()
    }

    /// Starts capturing again into the same movie: the next frame lands one second after the
    /// last one written, so the master has no gap. Throws when the display is gone or its
    /// size is no longer the movie's; the recording stays paused and `stop()` closes it.
    /// Does nothing when not paused.
    public func resume() async throws {
        let size: (width: Int, height: Int)? = try queue.sync {
            guard writer != nil, !isStopping, failure == nil, interruption == nil else {
                throw OneHertzError.writerFailed("the recorder was not running")
            }
            return paused ? self.size : nil
        }
        guard let size else { return }
        let capture = try await openStream()
        guard capture.width == size.width, capture.height == size.height else {
            try? await capture.stream.stopCapture()
            throw OneHertzError.writerFailed(
                "the display is \(capture.width)×\(capture.height) now and the recording is \(size.width)×\(size.height)")
        }
        let isWanted = queue.sync {
            // Stopped, or the new stream already failed, while it was starting.
            guard writer != nil, !isStopping, paused, interruption == nil else { return false }
            stream = capture.stream
            if let pausedAt { pausedSeconds = (pausedSeconds ?? 0) + max(0, Date().timeIntervalSince(pausedAt)) }
            pausedAt = nil
            timeline.rebase()
            paused = false
            return true
        }
        if !isWanted { try? await capture.stream.stopCapture() }
    }

    public func progress() -> Progress {
        queue.sync {
            var progress = Progress()
            progress.frames = writer?.frameCount ?? 0
            progress.repeatedFrames = repeated
            progress.droppedFrames = dropped
            return progress
        }
    }

    /// A small picture of the newest captured frame, or nil before the first frame and after stop.
    ///
    /// Only taking the frame happens on the recorder's queue; the conversion runs off it, so
    /// a slow one never delays a tick. Nothing is kept: each call converts afresh.
    public func preview(maxWidth: Int = 480) async -> CGImage? {
        // Off Swift's cooperative threads: waiting for the queue and the conversion both block.
        await withTaskExecutorPreference(BlockingExecutor.shared) {
            guard let frame = queue.sync(execute: { latest.frame }) else { return nil }
            return FramePreview.image(of: frame, maxWidth: maxWidth)
        }
    }

    /// True when `error` means the user has not allowed this app to record the screen.
    public static func isPermissionDenied(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == SCStreamErrorDomain && error.code == SCStreamError.Code.userDeclined.rawValue
    }

    /// Closes the movie, then stops capturing.
    public func stop() async throws -> Summary {
        let (stream, writer, interrupted): (SCStream?, MasterWriter?, Bool) = queue.sync {
            ticker?.cancel()
            ticker = nil
            let result = (self.stream, self.writer, interruption != nil)
            self.stream = nil
            self.writer = nil
            isStopping = true
            releaseFrames()
            return result
        }
        guard let writer else { throw OneHertzError.writerFailed("the recorder was not running") }
        // The movie first: it must not wait on the capture stream shutting down.
        let finished = await Result { try await writer.finish() }
        if let stream, !interrupted {
            try? await stream.stopCapture()
        }
        let (repeated, dropped, failure, interruption) = queue.sync { (self.repeated, self.dropped, self.failure, self.interruption) }
        if let failure { throw OneHertzError.writerFailed(failure) }
        try finished.get()

        let bytes = (try? FileManager.default.attributesOfItem(atPath: folder.master.path)[.size] as? Int) ?? 0
        let summary = Summary(
            frames: writer.frameCount, repeatedFrames: repeated, droppedFrames: dropped,
            seconds: writer.lastTime.isValid ? writer.lastTime.seconds + 1 : 0,
            bytes: bytes, interruption: interruption)
        try folder.writeNew(summary, to: folder.summary)
        return summary
    }

    // MARK: Frames (all on `queue`)

    public func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let info = (CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, let status = SCFrameStatus(rawValue: raw),
              status == .complete || status == .started,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer)
        else { return }
        // After a stop, a failure or an interruption nothing will write it: holding it would
        // keep a full-size surface (88 MB at 5K) for as long as this recorder lives.
        // Paused, nothing is kept either, and a stream `pause()` stopped may still deliver.
        guard !isStopping, !paused, stream !== retired, failure == nil, interruption == nil else { return }
        colourTags?.apply(to: buffer)
        // ScreenCaptureKit hands off this buffer on `queue`; once wrapped it is never mutated again.
        nonisolated(unsafe) let captured = buffer
        latest.store(CVReadOnlyPixelBuffer(unsafeBuffer: captured))
        if ticker == nil, writer != nil { startTicking() }
    }

    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        let stopped = ObjectIdentifier(stream)
        queue.async {
            // A stream `pause()` stopped reports an error afterwards: that is not an interruption.
            guard self.retired.map(ObjectIdentifier.init) != stopped else { return }
            guard self.interruption == nil, self.failure == nil else { return }
            self.interruption = error.localizedDescription
            self.ticker?.cancel()
            self.ticker = nil
            self.releaseFrames()
            self.notify(error.localizedDescription)
        }
    }

    /// The first tick fires at once, with the first frame; then one per second.
    private func startTicking() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .seconds(1), leeway: .milliseconds(20))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        ticker = timer
    }

    private func tick() {
        guard let writer, failure == nil, let buffer = latest.frame else { return }
        // The same clock the timer runs on: it does not advance while the Mac sleeps.
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        do {
            guard try writer.append(buffer, at: timeline.time(at: now, after: writer.lastTime)) else {
                dropped += 1
                refusals += 1
                if refusals >= Self.refusalLimit {
                    throw OneHertzError.writerFailed("the encoder took no frame for \(refusals) seconds")
                }
                return
            }
            refusals = 0
            let isRepeat = !latest.isFresh
            latest.markWritten()
            if isRepeat { repeated += 1 }
            // A repeated frame changed nothing. A fresh one may still be the same picture
            // delivered again, so it is measured.
            let changed: Int? = isRepeat ? 0 : buffer.withUnsafeBuffer { change.update(with: $0) }
            let wasPaused = pausedSeconds
            pausedSeconds = nil
            try context?.record(
                frame: writer.frameCount - 1, at: writer.lastTime.seconds, repeated: isRepeat, changed: changed,
                paused: wasPaused.map { ($0 * 10).rounded() / 10 })
        } catch {
            failure = error.localizedDescription
            ticker?.cancel()
            ticker = nil
            releaseFrames()
            notify(error.localizedDescription)
        }
    }

    /// Lets go of the newest frame and the change samples: nothing will write them.
    private func releaseFrames() {
        latest = LatestFrame()
        change = ScreenChange.Samples()
    }

    private func notify(_ reason: String) {
        let callback = onInterruption
        onInterruption = nil
        callback?(reason)
    }
}
