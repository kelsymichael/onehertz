import Foundation

/// One recording's folder: the master movie and the files that describe it.
/// Every file is created new. Nothing here overwrites or deletes.
public struct SessionFolder: Sendable, Equatable {
    public let url: URL

    public var master: URL { url.appendingPathComponent("master.mov") }
    public var session: URL { url.appendingPathComponent("session.json") }
    public var context: URL { url.appendingPathComponent("context.jsonl") }
    public var summary: URL { url.appendingPathComponent("summary.json") }

    public init(url: URL) {
        self.url = url
    }

    /// The same folder, however its URL was spelled (a URL built for an existing folder
    /// can carry a trailing slash that one built before it existed does not).
    public static func == (lhs: SessionFolder, rhs: SessionFolder) -> Bool {
        lhs.url.standardizedFileURL.path == rhs.url.standardizedFileURL.path
    }

    /// `~/Movies/onehertz/2026-01-02_03-04-05`, named for when the recording started.
    public static func standard(startingAt date: Date, in root: URL? = nil, timeZone: TimeZone = .current) -> SessionFolder {
        let name = date.formatted(Date.VerbatimFormatStyle(
            format: "\(year: .padded(4))-\(month: .twoDigits)-\(day: .twoDigits)_\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))-\(minute: .twoDigits)-\(second: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"),
            timeZone: timeZone,
            calendar: Calendar(identifier: .gregorian)))
        let root = root ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Movies").appendingPathComponent("onehertz")
        return SessionFolder(url: root.appendingPathComponent(name))
    }

    /// Creates the folder if needed. Fails if it already holds any file of a recording.
    public func create() throws {
        for file in [master, session, context, summary] where FileManager.default.fileExists(atPath: file.path) {
            throw OneHertzError.outputExists(file.path)
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    /// Writes `value` as JSON to a file that must not exist yet.
    public func writeNew<Value: Encodable>(_ value: Value, to file: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(value).write(to: file, options: .withoutOverwriting)
    }
}
