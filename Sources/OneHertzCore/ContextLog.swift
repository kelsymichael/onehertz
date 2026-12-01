import AppKit
import CoreGraphics
import Foundation

/// What was going on when a frame was captured. Counts and identifiers only: no window
/// titles, no typed text, no URLs.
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
}

/// Samples context once per frame and appends it to a JSON-lines file.
///
/// Not thread-safe: call from one queue.
public final class ContextLog: @unchecked Sendable {
    private let handle: FileHandle
    private let encoder: JSONEncoder
    private var counters: [CGEventType: UInt32] = [:]
    private let count: (CGEventType) -> UInt32

    private static let counted: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]

    /// Fails if anything already exists at `url`.
    public convenience init(url: URL) throws {
        try self.init(url: url) { CGEventSource.counterForEventType(.combinedSessionState, eventType: $0) }
    }

    /// `count` returns the running total of input events of one type.
    init(url: URL, count: @escaping (CGEventType) -> UInt32) throws {
        self.count = count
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
    public func record(frame: Int, at seconds: Double, repeated: Bool, changed: Int? = nil) throws {
        try append(sample(frame: frame, at: seconds, repeated: repeated, changed: changed))
    }

    public func append(_ sample: ContextSample) throws {
        var line = try encoder.encode(sample)
        line.append(0x0A)
        try handle.write(contentsOf: line)
    }

    func sample(frame: Int, at seconds: Double, repeated: Bool, changed: Int? = nil) -> ContextSample {
        func delta(_ type: CGEventType) -> Int {
            let now = count(type)
            let before = counters[type] ?? now
            counters[type] = now
            return Int(now &- before)
        }
        let front = NSWorkspace.shared.frontmostApplication
        let anyInput = CGEventType(rawValue: ~0) ?? .null
        return ContextSample(
            frame: frame, t: seconds, wall: Date(), repeated: repeated,
            app: front?.bundleIdentifier, appName: front?.localizedName,
            idle: CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput),
            keys: delta(.keyDown),
            clicks: delta(.leftMouseDown) + delta(.rightMouseDown),
            scrolls: delta(.scrollWheel),
            changed: changed)
    }
}
