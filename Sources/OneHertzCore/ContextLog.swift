import AppKit
import CoreGraphics
import Foundation

/// What was going on when a frame was captured: counts, identifiers and, unless turned off,
/// the front window's title. No typed text, no URLs. The log stays in the recording's
/// folder; anything shared names apps only (`SessionContext.shareableLine`).
public struct ContextSample: Codable, Sendable, Equatable {
    /// Frame index in the master, from 0.
    public var frame: Int
    /// Seconds since the recording started, on the master's timeline.
    public var t: Double
    /// Wall-clock time of the frame.
    public var wall: Date
    /// True when the screen had not changed and the previous frame was repeated.
    public var repeated: Bool
    /// Bundle identifier and name of the frontmost app.
    public var app: String?
    public var appName: String?
    /// Seconds since the last keyboard or pointer input.
    public var idle: Double
    /// Input events since the previous sample.
    public var keys: Int
    public var clicks: Int
    public var scrolls: Int
    /// About how many pixels of the screen changed since the previous frame (`ScreenChange`):
    /// 0 for a repeated frame. Absent in recordings made before it was measured.
    public var changed: Int? = nil
    /// Title of the frontmost app's front window, so the maintainer can see later what a
    /// clip was about. For a browser it is the page's title. Absent when titles are turned
    /// off, the app has no titled window, or the recording predates titles.
    public var title: String? = nil
    /// On the first frame after a pause: how many seconds the recording was paused before
    /// it. The master holds no gap there, so this is where a pause and its length are kept.
    /// Absent on every other frame. It stays in the recording's folder: a share copy shows
    /// nothing at a pause.
    public var paused: Double? = nil
    /// How many of `clicks` and `scrolls` software posted, not a mouse or trackpad
    /// (`PostedInput`). Absent when nothing was counting: `hz`, and recordings from before
    /// it was counted. Keys are not told apart.
    public var postedClicks: Int? = nil
    public var postedScrolls: Int? = nil
    /// The names of the processes that posted them, so a mouse helper that posts every
    /// scroll again can be told from a tool driving the Mac. Absent when nothing was posted.
    public var postedBy: [String]? = nil
}

/// Samples context once per frame and appends it to a JSON-lines file.
///
/// Not thread-safe: call from one queue.
public final class ContextLog: @unchecked Sendable {
    private let handle: FileHandle
    private let encoder: JSONEncoder
    private var counters: [CGEventType: UInt32] = [:]
    private let count: (CGEventType) -> UInt32
    private let titles: Bool
    private let frontWindowTitle: (pid_t) -> String?
    private let posted: () -> PostedInput.Totals?
    private var lastPosted: PostedInput.Totals?
    /// The title last read and whose window it was, for a repeated frame of the same app.
    private var lastTitle: (pid: pid_t, title: String?)?

    private static let counted: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]

    /// A title longer than this is cut: enough for a document and its app's suffix.
    static let titleLimit = 200

    /// Fails if anything already exists at `url`. `titles` logs the front window's title.
    public convenience init(url: URL, titles: Bool = true) throws {
        try self.init(url: url, titles: titles,
                      count: { CGEventSource.counterForEventType(.combinedSessionState, eventType: $0) },
                      frontWindowTitle: Self.frontWindowTitle(of:), posted: { PostedInput.shared.totals })
    }

    /// `count` returns the running total of input events of one type; `frontWindowTitle` the
    /// title of an app's front window, asked only when `titles` is on; `posted` the running
    /// totals of posted clicks and scrolls, nil when nothing counts them.
    init(url: URL, titles: Bool, count: @escaping (CGEventType) -> UInt32,
         frontWindowTitle: @escaping (pid_t) -> String?, posted: @escaping () -> PostedInput.Totals? = { nil }) throws {
        self.count = count
        self.posted = posted
        lastPosted = posted()
        self.titles = titles
        self.frontWindowTitle = frontWindowTitle
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_APPEND, 0o644)
        guard descriptor >= 0 else {
            if errno == EEXIST { throw OneHertzError.outputExists(url.path) }
            throw OneHertzError.writerFailed("could not create \(url.path): \(String(cString: strerror(errno)))")
        }
        handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(separator: .omitted)))
        }
        for type in Self.counted { counters[type] = count(type) }
    }

    /// Samples now and appends one line.
    public func record(frame: Int, at seconds: Double, repeated: Bool, changed: Int? = nil, paused: Double? = nil) throws {
        var sample = sample(frame: frame, at: seconds, repeated: repeated, changed: changed)
        sample.paused = paused
        try append(sample)
    }

    public func append(_ sample: ContextSample) throws {
        var line = try encoder.encode(sample)
        line.append(0x0A)
        try handle.write(contentsOf: line)
    }

    /// `front` is the frontmost app; tests pass their own process.
    func sample(frame: Int, at seconds: Double, repeated: Bool, changed: Int? = nil,
                front: NSRunningApplication? = NSWorkspace.shared.frontmostApplication) -> ContextSample {
        func delta(_ type: CGEventType) -> Int {
            let now = count(type)
            let before = counters[type] ?? now
            counters[type] = now
            return Int(now &- before)
        }
        let anyInput = CGEventType(rawValue: ~0) ?? .null
        // Posted input since the last sample; nothing for a sample whose start or end has no count.
        let postedNow = posted()
        let postedBefore = lastPosted
        lastPosted = postedNow
        var sample = ContextSample(
            frame: frame, t: seconds, wall: Date(), repeated: repeated,
            app: front?.bundleIdentifier, appName: front?.localizedName,
            idle: CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput),
            keys: delta(.keyDown),
            clicks: delta(.leftMouseDown) + delta(.rightMouseDown),
            scrolls: delta(.scrollWheel),
            changed: changed,
            title: titles ? front.flatMap { title(of: $0.processIdentifier, repeated: repeated) } : nil)
        if let postedNow, let postedBefore {
            sample.postedClicks = max(0, postedNow.clicks - postedBefore.clicks)
            sample.postedScrolls = max(0, postedNow.scrolls - postedBefore.scrolls)
            let posters = postedNow.posters(since: postedBefore)
            sample.postedBy = posters.isEmpty ? nil : posters
        }
        return sample
    }

    /// The front window's title. A repeated frame means the screen has not changed, so with
    /// the same app in front the title has not either: the last one is kept instead of
    /// asking the window server for every window on screen again.
    private func title(of pid: pid_t, repeated: Bool) -> String? {
        if repeated, let last = lastTitle, last.pid == pid { return last.title }
        let title = Self.cleaned(frontWindowTitle(pid))
        lastTitle = (pid, title)
        return title
    }

    /// No surrounding spaces or newlines, at most `titleLimit` characters; nil when empty.
    static func cleaned(_ title: String?) -> String? {
        guard let title else { return nil }
        let line = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(titleLimit))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return line.isEmpty ? nil : line
    }

    /// The title of `pid`'s frontmost titled window on screen, from the window list, which runs
    /// front to back. Window names need Screen Recording permission, which a recording has.
    static func frontWindowTitle(of pid: pid_t) -> String? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return nil }
        for window in windows {
            guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
                  window[kCGWindowLayer as String] as? Int == 0,
                  let name = window[kCGWindowName as String] as? String, !name.isEmpty
            else { continue }
            return name
        }
        return nil
    }
}
