import Foundation

/// A recording found on disk.
public struct Recording: Identifiable, Sendable, Equatable {
    public let folder: SessionFolder
    /// From `summary.json`; nil when the recording was not closed cleanly, or is still going.
    public let summary: ScreenRecorder.Summary?
    /// Size of the master movie in bytes.
    public let bytes: Int
    /// True while the master is still being written.
    public let isInProgress: Bool
    /// Frames per second of each complete playback copy beside the master.
    public let playbackRates: [Int]
    /// When the master was created, which is when the recording started.
    public let created: Date?

    public var id: String { folder.url.path }
    public var name: String { folder.url.lastPathComponent }
}

/// Reads the folder recordings are kept in. It only reads.
public enum RecordingLibrary {
    public static var standardRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Movies").appendingPathComponent("onehertz")
    }

    /// A master modified this recently, with no summary yet, is still being written:
    /// the recorder adds a fragment every five seconds.
    static let liveWindow: TimeInterval = 10

    /// Recordings under `root`, newest first. A folder counts when it holds a master movie.
    /// `active` is a recording this process is making right now.
    public static func recordings(in root: URL = standardRoot, limit: Int = 8, active: SessionFolder? = nil, now: Date = Date()) -> [Recording] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var found: [Recording] = []
        for name in names {
            let folder = SessionFolder(url: root.appendingPathComponent(name))
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: folder.master.path),
                  (attributes[.type] as? FileAttributeType) == .typeRegular
            else { continue }
            let summary = (try? Data(contentsOf: folder.summary)).flatMap { try? decoder.decode(ScreenRecorder.Summary.self, from: $0) }
            let modified = attributes[.modificationDate] as? Date
            let live = folder == active
                || (summary == nil && modified.map { now.timeIntervalSince($0) < liveWindow } == true)
            let rates = Set(copies(in: folder).filter(\.isComplete).map(\.framesPerSecond)).sorted()
            found.append(Recording(
                folder: folder, summary: summary, bytes: (attributes[.size] as? Int) ?? 0,
                isInProgress: live, playbackRates: live ? [] : rates,
                created: attributes[.creationDate] as? Date))
        }
        found.sort { ($0.created ?? .distantPast, $0.name) > ($1.created ?? .distantPast, $1.name) }
        return Array(found.prefix(limit))
    }

    // MARK: Playback copies

    public struct Copy: Sendable, Equatable {
        public let url: URL
        public let framesPerSecond: Int
        /// 1 for `timelapse-60fps.mov`, 2 for `timelapse-60fps-2.mov`, and so on.
        public let attempt: Int
        /// False for a copy that was cut off before it was finished: it cannot be played.
        public let isComplete: Bool
    }

    public static func copies(in folder: SessionFolder) -> [Copy] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.url.path)) ?? []
        return names.compactMap { name in
            guard let (rate, attempt) = parseCopyName(name) else { return nil }
            let url = folder.url.appendingPathComponent(name)
            return Copy(url: url, framesPerSecond: rate, attempt: attempt, isComplete: isComplete(movie: url))
        }
    }

    /// The newest complete copy at this rate, if there is one.
    public static func playableCopy(in folder: SessionFolder, framesPerSecond: Int) -> URL? {
        copies(in: folder)
            .filter { $0.framesPerSecond == framesPerSecond && $0.isComplete }
            .max { $0.attempt < $1.attempt }?.url
    }

    /// The first copy name at this rate that is not taken. An unfinished copy keeps its
    /// name, so a new attempt gets the next one instead of replacing it.
    public static func nextCopyURL(in folder: SessionFolder, framesPerSecond: Int) -> URL {
        var attempt = 1
        while true {
            let url = folder.url.appendingPathComponent(copyName(framesPerSecond: framesPerSecond, attempt: attempt))
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            attempt += 1
        }
    }

    static func copyName(framesPerSecond: Int, attempt: Int) -> String {
        attempt == 1 ? "timelapse-\(framesPerSecond)fps.mov" : "timelapse-\(framesPerSecond)fps-\(attempt).mov"
    }

    static func parseCopyName(_ name: String) -> (framesPerSecond: Int, attempt: Int)? {
        guard let match = name.wholeMatch(of: /timelapse-([0-9]{1,3})fps(?:-([0-9]{1,4}))?\.mov/),
              let rate = Int(match.1), rate > 0
        else { return nil }
        let attempt = match.2.flatMap { Int($0) } ?? 1
        guard attempt >= 1 else { return nil }
        return (rate, attempt)
    }

    /// True when the movie file has its index (a top-level `moov` box). A copy cut off
    /// before it was finished has none and will not play. Reads box headers only.
    public static func isComplete(movie url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let end = try? handle.seekToEnd() else { return false }
        var offset: UInt64 = 0
        while offset + 8 <= end {
            guard (try? handle.seek(toOffset: offset)) != nil,
                  let header = try? handle.read(upToCount: 16), header.count >= 8
            else { return false }
            let bytes = [UInt8](header)
            func number(_ range: Range<Int>) -> UInt64 { bytes[range].reduce(0) { $0 << 8 | UInt64($1) } }
            let type = String(decoding: bytes[4..<8], as: UTF8.self)
            if type == "moov" { return true }
            var size = number(0..<4)
            if size == 1 {
                guard bytes.count >= 16 else { return false }
                size = number(8..<16)
            } else if size == 0 {
                return false   // runs to the end of the file
            }
            guard size >= 8 else { return false }
            offset += size
        }
        return false
    }
}
