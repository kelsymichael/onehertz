import Foundation

/// What a session file (one copy made of several recordings) was made from, kept beside it
/// as a small JSON file so the app can say so. It names recordings by folder name, never a
/// path, and holds no window titles or app names. It stays on this Mac: nothing in a share
/// copy refers to it.
public struct SessionRecord: Codable, Sendable, Equatable {
    public static let currentVersion = 1

    public var version: Int
    /// The recordings' folder names, in the order the video plays them.
    public var sources: [String]
    /// The speed the video was made at (60, 120, 240 or 480).
    public var speed: Int
    public var height: Int
    public var made: Date
    /// How long the video plays.
    public var videoSeconds: Double
    /// The sources' recorded time added up, time away included.
    public var recordedSeconds: Double

    public init(sources: [String], speed: Int, height: Int, made: Date, videoSeconds: Double, recordedSeconds: Double) {
        self.version = Self.currentVersion
        self.sources = sources
        self.speed = speed
        self.height = height
        self.made = made
        self.videoSeconds = videoSeconds
        self.recordedSeconds = recordedSeconds
    }

    /// The record of a session just exported from `sources` (each master sits in its
    /// recording's folder, whose name is kept) with `preset`.
    public init(sources: [ShareExporter.Source], preset: ShareExporter.Preset, result: ShareExporter.Result, made: Date = Date()) {
        self.init(
            sources: sources.map { $0.master.deletingLastPathComponent().lastPathComponent },
            speed: preset.speed.rawValue, height: preset.height, made: made,
            videoSeconds: result.seconds, recordedSeconds: Double(result.masterFrames))
    }

    /// The file beside a session movie:the movie's name with `.json` in place of `.mp4`.
    public static func sidecarURL(for movie: URL) -> URL {
        movie.deletingPathExtension().appendingPathExtension("json")
    }

    /// Writes the sidecar beside `movie`. Fails when one is already there.
    @discardableResult
    public func writeNew(beside movie: URL) throws -> URL {
        let url = Self.sidecarURL(for: movie)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard !FileManager.default.fileExists(atPath: url.path) else { throw OneHertzError.outputExists(url.path) }
        try encoder.encode(self).write(to: url, options: .withoutOverwriting)
        return url
    }

    /// nil for a file that is missing, unreadable or of a version this build does not know.
    public static func read(beside movie: URL) -> SessionRecord? {
        guard let data = try? Data(contentsOf: sidecarURL(for: movie)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let record = try? decoder.decode(SessionRecord.self, from: data),
              record.version == currentVersion, !record.sources.isEmpty
        else { return nil }
        return record
    }
}

/// A session file found in the Sessions folder, with what is known about it.
public struct SessionCopy: Identifiable, Sendable, Equatable {
    public let url: URL
    public let bytes: Int
    /// nil for a file made before sidecars: only `nameFacts` is known.
    public let record: SessionRecord?
    /// What the file's name gives.
    public let nameFacts: NameFacts
    /// When the file was made, from the sidecar, else from the file.
    public let made: Date?

    public struct NameFacts: Sendable, Equatable {
        public var first: String
        public var clips: Int
        public var height: Int
        public var speed: Int

        public init(first: String, clips: Int, height: Int, speed: Int) {
            self.first = first
            self.clips = clips
            self.height = height
            self.speed = speed
        }
    }

    public var id: String { url.path }
    /// The folder name of the recording the video starts with.
    public var firstSource: String { record?.sources.first ?? nameFacts.first }
    public var clipCount: Int { record?.sources.count ?? nameFacts.clips }
    public var speed: Int { record?.speed ?? nameFacts.speed }

    public init(url: URL, bytes: Int, record: SessionRecord?, nameFacts: NameFacts, made: Date?) {
        self.url = url
        self.bytes = bytes
        self.record = record
        self.nameFacts = nameFacts
        self.made = made
    }

    /// Reads "session-<first>-<n>-clip(s)-<height>p-<speed>x[-<attempt>].mp4".
    static func parse(name: String) -> NameFacts? {
        guard let match = name.wholeMatch(
            of: /session-(.+)-([0-9]{1,4})-clips?-([0-9]{3,4})p-([0-9]{2,3})x(?:-[0-9]{1,4})?\.mp4/),
            let clips = Int(match.2), let height = Int(match.3), let speed = Int(match.4)
        else { return nil }
        return NameFacts(first: String(match.1), clips: clips, height: height, speed: speed)
    }
}

extension RecordingLibrary {
    /// The session files in `root`'s Sessions folder, newest first. It only reads. A file
    /// without a sidecar is listed with what its name gives; a file that is not finished (no
    /// movie index), not named as a session, or unreadable is left out.
    public static func sessions(in root: URL = standardRoot) -> [SessionCopy] {
        let folder = sessionsFolder(in: root)
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        var found: [SessionCopy] = []
        for url in urls where url.pathExtension == "mp4" {
            guard let facts = SessionCopy.parse(name: url.lastPathComponent),
                  let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                  isComplete(movie: url)
            else { continue }
            let record = SessionRecord.read(beside: url)
            found.append(SessionCopy(
                url: url, bytes: values.fileSize ?? 0, record: record, nameFacts: facts,
                made: record?.made ?? values.contentModificationDate))
        }
        return found.sorted { ($0.made ?? .distantPast, $0.url.lastPathComponent) > ($1.made ?? .distantPast, $1.url.lastPathComponent) }
    }
}
