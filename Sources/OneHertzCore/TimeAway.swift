import AVFoundation
import Foundation

/// The stretches of a recording when nobody was at the Mac. Share copies leave them out and
/// mark each long one with a short hold; the master keeps every frame.
///
/// Away is two minutes or more with no keyboard or pointer input and nothing happening on
/// screen, or any time the screen is locked. Something that keeps moving while nobody types,
/// down to an agent's 30-pixel spinner, keeps its stretch: watching a render is not being
/// away (research/2026-12-01/time-away).
public struct TimeAway: Sendable, Equatable {
    /// Master frames to leave out, in order, never overlapping or touching.
    public let spans: [Range<Int>]

    public init(spans: [Range<Int>]) {
        self.spans = Self.merged(spans)
    }

    public static let none = TimeAway(spans: [])

    /// A quiet stretch counts as time away once it lasts this many frames (seconds).
    public static let minimumFrames = 120

    /// A change on screen counts as something happening only when another one comes within
    /// this many frames of it. The menu-bar clock changes once a minute; a spinner, a timer
    /// or a streaming reply changes every second or two.
    static let companionFrames = 20

    public var skippedFrames: Int { spans.reduce(0) { $0 + $1.count } }

    /// The spans a copy marks with a hold. Shorter ones, a moment at the lock screen, are
    /// cut without a mark.
    public var marked: [Range<Int>] { spans.filter { $0.count >= Self.minimumFrames } }

    /// Frames left of a master of `masterFrames` frames once the spans are taken out.
    public func keptFrames(of masterFrames: Int) -> Int {
        let skipped = spans.reduce(0) { $0 + max(0, min($1.upperBound, masterFrames) - $1.lowerBound) }
        return max(0, masterFrames - skipped)
    }

    // MARK: The rule

    /// What one frame of a recording says about whether someone was there.
    public struct Second: Sendable, Equatable {
        public enum Screen: Sendable, Equatable {
            case changed, still, unknown
        }

        /// Keyboard or pointer input arrived in the second before the frame, or there is no
        /// record either way. A frame nobody can vouch for is never cut.
        public var touched: Bool
        public var locked: Bool
        public var screen: Screen

        public init(touched: Bool, locked: Bool = false, screen: Screen) {
            self.touched = touched
            self.locked = locked
            self.screen = screen
        }
    }

    /// For each frame, whether something was happening on screen: a change with another
    /// within `companionFrames` of it.
    static func happening(in seconds: [Second]) -> [Bool] {
        let changes = seconds.indices.filter { seconds[$0].screen == .changed }
        var happening = [Bool](repeating: false, count: seconds.count)
        for (index, frame) in changes.enumerated() {
            let before = index > 0 && frame - changes[index - 1] <= companionFrames
            let after = index + 1 < changes.count && changes[index + 1] - frame <= companionFrames
            happening[frame] = before || after
        }
        return happening
    }

    public static func find(in seconds: [Second]) -> TimeAway {
        let happening = happening(in: seconds)

        var spans: [Range<Int>] = []
        var quietSince: Int?
        var lockedSince: Int?
        for (frame, second) in seconds.enumerated() {
            if !second.touched && !happening[frame] {
                quietSince = quietSince ?? frame
            } else if let start = quietSince {
                if frame - start >= minimumFrames { spans.append(start..<frame) }
                quietSince = nil
            }
            if second.locked {
                lockedSince = lockedSince ?? frame
            } else if let start = lockedSince {
                spans.append(start..<frame)
                lockedSince = nil
            }
        }
        if let start = quietSince, seconds.count - start >= minimumFrames { spans.append(start..<seconds.count) }
        if let start = lockedSince { spans.append(start..<seconds.count) }
        return TimeAway(spans: spans)
    }

    private static func merged(_ spans: [Range<Int>]) -> [Range<Int>] {
        var result: [Range<Int>] = []
        for span in spans.filter({ !$0.isEmpty }).sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = result.last, span.lowerBound <= last.upperBound {
                result[result.count - 1] = last.lowerBound..<max(last.upperBound, span.upperBound)
            } else {
                result.append(span)
            }
        }
        return result
    }

    // MARK: Measuring a recording

    /// The size of one compressed frame of a master, and whether it is a keyframe.
    struct FrameSize: Sendable, Equatable {
        var bytes: Int
        var isKeyframe: Bool
    }

    /// Reads a recording's context log and its master's index (not its frames). Without a
    /// context log nothing is away.
    public static func measure(folder: SessionFolder) async throws -> TimeAway {
        let asset = AVURLAsset(url: folder.master)
        guard let track = try await asset.loadTracks(withMediaType: .video).first,
              let format = try await track.load(.formatDescriptions).first
        else { throw OneHertzError.noVideoTrack(folder.master.path) }
        let size = CMVideoFormatDescriptionGetDimensions(format)
        return try await withTaskExecutorPreference(BlockingExecutor.shared) {
            var sizes: [FrameSize] = []
            if let cursor = track.makeSampleCursorAtFirstSampleInDecodeOrder() {
                repeat {
                    sizes.append(FrameSize(
                        bytes: Int(cursor.currentSampleStorageRange.length),
                        isKeyframe: cursor.currentSampleSyncInfo.sampleIsFullSync.boolValue))
                } while cursor.stepInDecodeOrder(byCount: 1) == 1
            }
            guard FileManager.default.fileExists(atPath: folder.context.path) else { return .none }
            let context = try Data(contentsOf: folder.context)
            let seconds = Self.seconds(context: context, frames: sizes, pixels: Int(size.width) * Int(size.height))
            return find(in: seconds)
        }
    }

    /// One line of `context.jsonl`, the fields this needs.
    private struct Line: Decodable {
        var frame: Int
        var idle: Double
        var keys: Int
        var clicks: Int
        var scrolls: Int
        var app: String?
        var changed: Int?
    }

    static let lockScreenApp = "com.apple.loginwindow"

    /// Fewer pixels than this, a caret blink or an edge of the screen settling, is not a change.
    static let changedPixels = 160

    /// Frames that follow a keyframe and settle its compression noise, too large to read.
    static let settlingFrames = 5

    /// Above this a frame of a recording from before change was measured counts as changed:
    /// 2,000 bytes at 5120 × 2880, where a still frame costs 800 to 2,400 bytes and a moving
    /// spinner about 2,000 to 2,500. Scaled by the frame's area, never under 800.
    static func changedBytes(pixels: Int) -> Int {
        max(800, Int(2000 * Double(pixels) / Double(5120 * 2880)))
    }

    /// Per-frame facts from a context log and a master's frame sizes. A frame the log does not
    /// mention counts as touched. A frame the log measured is judged by its measurement; one
    /// from an older recording by its compressed size.
    static func seconds(context: Data, frames: [FrameSize], pixels: Int) -> [Second] {
        let decoder = JSONDecoder()
        var lines: [Int: Line] = [:]
        for row in context.split(separator: UInt8(ascii: "\n")) {
            guard let line = try? decoder.decode(Line.self, from: row), line.frame >= 0 else { continue }
            lines[line.frame] = line
        }
        let limit = changedBytes(pixels: pixels)
        var sinceKeyframe = Int.max / 2
        return frames.enumerated().map { frame, size in
            sinceKeyframe = size.isKeyframe ? 0 : sinceKeyframe + 1
            guard let line = lines[frame] else { return Second(touched: true, screen: .unknown) }
            let screen: Second.Screen
            if let changed = line.changed {
                screen = changed >= changedPixels ? .changed : .still
            } else if sinceKeyframe <= settlingFrames {
                screen = .unknown
            } else {
                screen = size.bytes > limit ? .changed : .still
            }
            return Second(
                touched: line.keys + line.clicks + line.scrolls > 0 || line.idle < 1,
                locked: line.app == lockScreenApp,
                screen: screen)
        }
    }
}
