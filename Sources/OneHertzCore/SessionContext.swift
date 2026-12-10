import Foundation

/// What a recording was about: how long each app and each window was in front.
///
/// Window titles are for the maintainer's own list on this Mac (`line`). Anything shared or
/// shown to others uses `shareableLine`, which names apps only.
public struct SessionContext: Sendable, Equatable {
    public struct App: Sendable, Equatable {
        public var name: String
        public var bundleID: String?
        public var seconds: Int

        public init(name: String, bundleID: String? = nil, seconds: Int) {
            self.name = name
            self.bundleID = bundleID
            self.seconds = seconds
        }
    }

    public struct Window: Sendable, Equatable {
        /// The app's name, as in `App.name`.
        public var app: String
        public var title: String
        public var seconds: Int
    }

    /// Most time first, ties by name.
    public var apps: [App]
    /// Most time first, ties by app and title.
    public var windows: [Window]
    /// Frames counted: one second each, leaving out the lock screen, this app and time away.
    public var seconds: Int

    /// Without a measured `TimeAway`, idle this long or longer counts as away from the desk,
    /// so a long walk-away with Finder in front does not make Finder the session's app. It
    /// is rougher than `TimeAway`, which also keeps a stretch where the screen moves (a render
    /// watched without touching anything): pass the measured time away when there is one.
    static let awaySeconds = Double(TimeAway.minimumFrames)

    /// Bundle ids of OneHertz itself, the dev build and the release.
    static let ownApp = "design.kelsy.onehertz"

    /// From sums already made, such as several recordings' apps put together.
    public init(apps: [App], windows: [Window], seconds: Int) {
        self.apps = apps
        self.windows = windows
        self.seconds = seconds
    }

    /// Reads `folder.context`. Nil when the file is missing. Skips lines that do not decode
    /// (a trailing partial line of a recording in progress). With `away`, the frames in its
    /// spans are left out, as the share copies leave them out; without, long idle is.
    public static func read(folder: SessionFolder, away: TimeAway? = nil) throws -> SessionContext? {
        guard FileManager.default.fileExists(atPath: folder.context.path) else { return nil }
        let data = try Data(contentsOf: folder.context)
        let decoder = JSONDecoder()
        let lines = data.split(separator: UInt8(ascii: "\n")).lazy.compactMap { try? decoder.decode(Line.self, from: $0) }
        return SessionContext(lines: lines, away: away)
    }

    /// Builds from samples, for tests and callers that already have them.
    public init(samples: some Sequence<ContextSample>, away: TimeAway? = nil) {
        self.init(
            lines: samples.lazy.map { Line(frame: $0.frame, app: $0.app, appName: $0.appName, idle: $0.idle, title: $0.title) },
            away: away)
    }

    /// The private line for this Mac's own list: the top app and its most-used window title,
    /// "Figma · Menubar UI"; just "Figma" when it has no title; nil when nothing counted.
    public var line: String? {
        guard let top = apps.first else { return nil }
        guard let window = windows.first(where: { $0.app == top.name }) else { return top.name }
        return "\(top.name) · \(window.title)"
    }

    /// App names only, for anything shared or shown to others: up to the top three,
    /// "Figma, Xcode, Safari".
    public var shareableLine: String? {
        apps.isEmpty ? nil : apps.prefix(3).map(\.name).joined(separator: ", ")
    }

    /// An app counts as used in a recording when it was in front this many seconds or more.
    public static let usedSeconds = 60

    /// The names of the apps this recording used, most time first: every app in front for
    /// `usedSeconds` or more, and always the app in front the longest, so a recording
    /// shorter than a minute, or one spent hopping between apps, still has its app. Names
    /// only, each once.
    public var usedApps: [String] {
        var names: [String] = []
        for (index, app) in apps.enumerated() where index == 0 || app.seconds >= Self.usedSeconds {
            if !names.contains(app.name) { names.append(app.name) }
        }
        return names
    }

    // MARK: Counting

    /// One line of `context.jsonl`, the fields this needs. Decoding only these keeps an
    /// eight-hour log quick to read.
    private struct Line: Decodable {
        /// The frame's index in the master. Lines without one count by position.
        var frame: Int?
        var app: String?
        var appName: String?
        var idle: Double
        var title: String?
    }

    private struct WindowKey: Hashable {
        var app: String
        var title: String
    }

    private init(lines: some Sequence<Line>, away: TimeAway?) {
        // Keyed by bundle id, or by name for an app without one.
        var apps: [String: App] = [:]
        var windows: [WindowKey: Int] = [:]
        var seconds = 0
        for (position, line) in lines.enumerated() {
            let frame = line.frame ?? position
            let isAway = away.map { $0.spans.contains { $0.contains(frame) } } ?? (line.idle >= Self.awaySeconds)
            guard !isAway,
                  line.app != TimeAway.lockScreenApp,
                  line.app?.hasPrefix(Self.ownApp) != true,
                  let key = line.app ?? line.appName
            else { continue }
            seconds += 1
            apps[key, default: App(name: key, bundleID: line.app, seconds: 0)].seconds += 1
            if let name = line.appName { apps[key]?.name = name }
            if let title = line.title, !title.isEmpty { windows[WindowKey(app: key, title: title), default: 0] += 1 }
        }
        self.apps = apps.values.sorted { ($1.seconds, $0.name, $0.bundleID ?? "") < ($0.seconds, $1.name, $1.bundleID ?? "") }
        self.windows = windows.map { Window(app: apps[$0.key.app]?.name ?? $0.key.app, title: $0.key.title, seconds: $0.value) }
            .sorted { ($1.seconds, $0.app, $0.title) < ($0.seconds, $1.app, $1.title) }
        self.seconds = seconds
    }
}
