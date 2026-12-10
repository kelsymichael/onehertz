import Foundation

/// An estimate of how much of a recording the person drove and how much went on without
/// them touching anything: an agent working, a build, something playing.
///
/// It is an estimate because the log cannot tell who made a change on screen. Software
/// that drives the Mac through accessibility, or works in a terminal, sends no keyboard or
/// pointer input at all, so its work shows only as a screen that keeps changing while no
/// input arrives; a video does the same (research/2026-12-10/agent-input). Input that
/// software posts as events counts as the person's here.
public struct Hands: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// Input arrived, or the stretch without it was short or nothing was happening.
        case on
        /// Software was clicking: counted from the events it posted
        /// (`PostedInput`), not estimated. Only in recordings whose log counts them.
        case agent
        /// The screen kept changing through `minimumFrames` or more without input.
        case off
        /// Time away, as share copies leave it out.
        case away
    }

    public struct Span: Sendable, Equatable {
        public var kind: Kind
        public var frames: Range<Int>

        public init(kind: Kind, frames: Range<Int>) {
            self.kind = kind
            self.frames = frames
        }
    }

    /// Every frame once, in order; neighbours differ in kind.
    public let spans: [Span]
    /// The apps in front while hands were off, most time first, at most three, each for
    /// `appFrames` or more. Names only.
    public let offApps: [String]

    public init(spans: [Span], offApps: [String] = []) {
        self.spans = spans
        self.offApps = offApps
    }

    /// A stretch without input counts as hands off once it lasts this many frames (seconds).
    /// In the maintainer's library one in twenty of the frames with something happening came
    /// 10 s or more after the last input, most of them with a chat app, a terminal or a
    /// design tool in front (research/2026-12-10/agent-input).
    public static let minimumFrames = 10

    /// An app is named in `offApps` once it was in front this many hands-off frames.
    static let appFrames = 10

    public var frames: Int { spans.last?.frames.upperBound ?? 0 }

    public func seconds(_ kind: Kind) -> Int {
        spans.reduce(0) { $0 + ($1.kind == kind ? $1.frames.count : 0) }
    }

    /// The share of the time someone or something was at work (not away) that was of
    /// `kind`, 0 to 1. Nil when all of it was away.
    public func share(_ kind: Kind) -> Double? {
        let working = frames - seconds(.away)
        return working > 0 ? Double(seconds(kind)) / Double(working) : nil
    }

    public var offShare: Double? { share(.off) }

    // MARK: The rule

    /// In each run of `minimumFrames` or more frames without input, the frames from the first
    /// with something happening on screen to the last are hands off: a pause in the output
    /// between two bursts stays with them, the quiet before and after does not. Time away
    /// and the lock screen are away whatever else they are.
    public static func find(in seconds: [TimeAway.Second], away: TimeAway = .none) -> [Kind] {
        let happening = TimeAway.happening(in: seconds)
        var kinds = [Kind](repeating: .on, count: seconds.count)
        var start: Int?
        func close(_ end: Int) {
            guard let from = start, end - from >= minimumFrames,
                  let first = (from..<end).first(where: { happening[$0] }),
                  let last = (from..<end).last(where: { happening[$0] })
            else { return }
            for frame in first...last { kinds[frame] = .off }
        }
        for (frame, second) in seconds.enumerated() {
            if second.touched {
                close(frame)
                start = nil
            } else {
                start = start ?? frame
            }
        }
        close(seconds.count)
        for span in away.spans {
            for frame in span.clamped(to: 0..<seconds.count) { kinds[frame] = .away }
        }
        for (frame, second) in seconds.enumerated() where second.locked { kinds[frame] = .away }
        return kinds
    }

    /// Which frames software was driving, from clicks alone: `posted` and `hardware` are each
    /// frame's posted clicks and its clicks from a mouse or trackpad. A frame is one when it
    /// has a posted click and no hardware click; so are the frames between two such frames
    /// `minimumFrames` or less apart when none of them has a hardware click (the tool
    /// looking at the screen between two actions). Scrolls decide nothing: a mouse helper
    /// posts the person's own. Keys cannot be told apart.
    static func agentFrames(posted: [Int], hardware: [Int]) -> [Bool] {
        var agent = zip(posted, hardware).map { $0 > 0 && $1 <= 0 }
        var last: Int?
        for frame in agent.indices {
            if hardware[frame] > 0 { last = nil }
            guard agent[frame] else { continue }
            if let from = last, frame - from <= minimumFrames {
                for between in (from + 1)..<frame { agent[between] = true }
            }
            last = frame
        }
        return agent
    }

    // MARK: Reading a recording

    /// Reads `folder.context`. Nil when there is no log, or when it does not say how much of
    /// the screen changed (a recording from before `changed`): without that there is nothing
    /// to estimate from. Reads the log only, never the master.
    public static func read(folder: SessionFolder, away: TimeAway = .none) throws -> Hands? {
        guard FileManager.default.fileExists(atPath: folder.context.path) else { return nil }
        return Hands(context: try Data(contentsOf: folder.context), away: away)
    }

    /// One line of `context.jsonl`, the fields this needs.
    private struct Line: Decodable {
        var frame: Int
        var idle: Double
        var keys: Int
        var clicks: Int
        var scrolls: Int
        var app: String?
        var appName: String?
        var changed: Int?
        var postedClicks: Int?
    }

    init?(context: Data, away: TimeAway = .none) {
        let decoder = JSONDecoder()
        var lines: [Int: Line] = [:]
        for row in context.split(separator: UInt8(ascii: "\n")) {
            guard let line = try? decoder.decode(Line.self, from: row), line.frame >= 0 else { continue }
            lines[line.frame] = line
        }
        guard let last = lines.keys.max(), lines.values.contains(where: { $0.changed != nil }) else { return nil }
        // A frame the log does not mention counts as touched, as for time away.
        let seconds = (0...last).map { frame -> TimeAway.Second in
            guard let line = lines[frame] else { return TimeAway.Second(touched: true, screen: .unknown) }
            return TimeAway.Second(
                touched: line.keys + line.clicks + line.scrolls > 0 || line.idle < 1,
                locked: line.app == TimeAway.lockScreenApp,
                screen: line.changed.map { $0 >= TimeAway.changedPixels ? .changed : .still } ?? .unknown)
        }
        var kinds = Self.find(in: seconds, away: away)
        let posted = (0...last).map { lines[$0]?.postedClicks ?? 0 }
        let hardware = (0...last).map { (lines[$0]?.clicks ?? 0) - posted[$0] }
        for (frame, isAgent) in Self.agentFrames(posted: posted, hardware: hardware).enumerated() where isAgent && kinds[frame] != .away {
            kinds[frame] = .agent
        }
        var spans: [Span] = []
        var apps: [String: Int] = [:]
        for (frame, kind) in kinds.enumerated() {
            if let open = spans.last, open.kind == kind {
                spans[spans.count - 1].frames = open.frames.lowerBound..<(frame + 1)
            } else {
                spans.append(Span(kind: kind, frames: frame..<(frame + 1)))
            }
            if kind == .off, let line = lines[frame], line.app?.hasPrefix(SessionContext.ownApp) != true,
               let name = line.appName ?? line.app {
                apps[name, default: 0] += 1
            }
        }
        self.spans = spans
        self.offApps = apps.filter { $0.value >= Self.appFrames }
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .prefix(3).map(\.key)
    }
}
