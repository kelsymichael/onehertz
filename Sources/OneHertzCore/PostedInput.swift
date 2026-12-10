import AppKit
import CoreGraphics
import Darwin
import os

/// Running counts of the clicks and scrolls that software posted, as opposed to the ones
/// that came from a mouse or trackpad: what a tool that takes the pointer to drive the Mac
/// produces.
///
/// An event says who made it: the posting process's id, 0 for hardware. An AppKit global
/// monitor reports that for mouse buttons and scrolls with no permission from macOS; keys
/// would need Input Monitoring and are not counted (research/2026-12-10/agent-input). It
/// reads an event's type and that one field, never a position or a key. A global monitor
/// is only called in a process that runs an `NSApplication`: the app, not `hz`. Software
/// that works through accessibility posts no events and is not seen here.
///
/// Posted is not always an agent. A mouse maker's helper that smooths scrolling posts
/// every scroll of the person's own wheel again, so on such a Mac all scrolls read as
/// posted (seen on the maintainer's; its clicks still came from hardware). So each count
/// comes with the name of the process that posted it, and `Hands` goes by clicks alone.
public final class PostedInput: Sendable {
    public static let shared = PostedInput()

    public struct Totals: Sendable, Equatable {
        public var clicks = 0
        public var scrolls = 0
        /// Events posted so far by each process, by its name ("?" when it had already exited).
        public var byPoster: [String: Int] = [:]

        public init(clicks: Int = 0, scrolls: Int = 0, byPoster: [String: Int] = [:]) {
            self.clicks = clicks
            self.scrolls = scrolls
            self.byPoster = byPoster
        }

        /// The processes that posted between `earlier` and these totals, by name, in order.
        public func posters(since earlier: Totals) -> [String] {
            byPoster.filter { $0.value > (earlier.byPoster[$0.key] ?? 0) }.keys.sorted()
        }
    }

    private struct State {
        var totals = Totals()
        var isWatching = false
        var names: [Int64: String] = [:]
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    init() {}

    /// The totals since `start()`, or nil when nothing is watching: then nothing is known
    /// either way, which is not the same as none.
    public var totals: Totals? {
        state.withLock { $0.isWatching ? $0.totals : nil }
    }

    /// Starts counting, once for the life of the process. The monitor is never removed: it
    /// costs a call per click or scroll, and a recording may start at any time.
    @MainActor public func start() {
        let isFirst = state.withLock { state -> Bool in
            if state.isWatching { return false }
            state.isWatching = true
            return true
        }
        guard isFirst else { return }
        _ = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] event in
            guard let cgEvent = event.cgEvent else { return }
            self?.note(type: cgEvent.type, sourceProcess: cgEvent.getIntegerValueField(.eventSourceUnixProcessID))
        }
    }

    /// One event of `type`, posted by `sourceProcess` (0 for hardware, which is not counted).
    /// `name` gives a process's name, asked once per process.
    func note(type: CGEventType, sourceProcess: Int64, name: (Int64) -> String = PostedInput.processName) {
        guard sourceProcess != 0 else { return }
        // `name` is only called here, under the lock, never kept.
        state.withLockUnchecked {
            switch type {
            case .leftMouseDown, .rightMouseDown: $0.totals.clicks += 1
            case .scrollWheel: $0.totals.scrolls += 1
            default: return
            }
            let poster = $0.names[sourceProcess] ?? name(sourceProcess)
            $0.names[sourceProcess] = poster
            $0.totals.byPoster[poster, default: 0] += 1
        }
    }

    /// The short name of a running process, "?" when there is none by that id any more.
    static func processName(_ process: Int64) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        proc_name(Int32(truncatingIfNeeded: process), &buffer, UInt32(buffer.count))
        let name = String(cString: buffer)
        return name.isEmpty ? "?" : name
    }

    /// For tests: counting without a monitor.
    func watchWithoutMonitor() {
        state.withLock { $0.isWatching = true }
    }
}
