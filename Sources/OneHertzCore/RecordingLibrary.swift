import Foundation
import os

/// A recording found on disk.
public struct Recording: Identifiable, Sendable, Equatable {
    public let folder: SessionFolder
    /// From `summary.json`; nil when the recording was not closed cleanly, or is still going.
    public let summary: ScreenRecorder.Summary?
    /// Size of the master movie in bytes.
    public let bytes: Int
    /// True while the master is still being written.
    public let isInProgress: Bool
    /// The kinds of playback copy beside the master that can be played as they are.
    public let playable: Set<RecordingLibrary.Copy.Kind>
    /// The newest playable file of each of those kinds, found by the same listing.
    public let playableURLs: [RecordingLibrary.Copy.Kind: URL]
    /// When the master was created, which is when the recording started.
    public let created: Date?
    /// The time away its share copies leave out, once it has been measured.
    public var away: TimeAway?
    /// What the person noted about it (a title, favorite, a project), from the newest notes
    /// file in its folder; nil when there is none.
    public var notes: ClipNotes?

    public init(
        folder: SessionFolder, summary: ScreenRecorder.Summary?, bytes: Int, isInProgress: Bool,
        playable: Set<RecordingLibrary.Copy.Kind>, created: Date?, away: TimeAway? = nil,
        playableURLs: [RecordingLibrary.Copy.Kind: URL] = [:]
    ) {
        self.folder = folder
        self.summary = summary
        self.bytes = bytes
        self.isInProgress = isInProgress
        self.playable = playable
        self.playableURLs = playableURLs
        self.created = created
        self.away = away
    }

    public var id: String { folder.url.path }

    /// This recording with other notes.
    public func with(notes: ClipNotes?) -> Recording {
        var copy = self
        copy.notes = notes
        return copy
    }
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
            // One listing, one examination of each copy: the kinds and their files both come from it.
            var urls: [Copy.Kind: URL] = [:]
            var newest: [Copy.Kind: Int] = [:]
            for copy in copies(in: folder) where copy.isPlayable && copy.attempt > (newest[copy.kind] ?? 0) {
                newest[copy.kind] = copy.attempt
                urls[copy.kind] = copy.url
            }
            let playable = Set(urls.keys)
            found.append(Recording(
                folder: folder, summary: summary, bytes: (attributes[.size] as? Int) ?? 0,
                isInProgress: live, playable: live ? [] : playable,
                created: attributes[.creationDate] as? Date, playableURLs: live ? [:] : urls))
            found[found.count - 1].notes = ClipNotes.read(in: folder.url)?.notes
        }
        found.sort { ($0.created ?? .distantPast, $0.name) > ($1.created ?? .distantPast, $1.name) }
        return Array(found.prefix(limit))
    }

    /// The person's projects, from the newest list at the library's top level; an empty list when there is none.
    public static func projects(in root: URL = standardRoot) -> ProjectList {
        ProjectList.read(in: root)?.list ?? ProjectList(projects: [])
    }

    // MARK: Playback copies

    public struct Copy: Sendable, Equatable {
        public enum Kind: Sendable, Hashable {
            /// The master's own compressed frames, re-timed: `timelapse-60fps.mov`.
            case original(framesPerSecond: Int)
            /// A small re-encoded copy at 60 fps, up to `height` pixels tall, that leaves out
            /// time away: `share-1080p-60x.mp4`.
            case share(speed: ShareExporter.Speed, height: Int)

            /// The height of the share copies the app makes.
            public static let standardHeight = 1080
            /// The copy offered first: every frame, 1080p.
            public static let standard = Kind.share(speed: .x60, height: standardHeight)

            /// How long this kind of copy of a master with `masterFrames` frames plays. A share
            /// copy leaves out `away`; an original keeps every frame.
            public func seconds(masterFrames: Int, away: TimeAway? = nil) -> Double {
                switch self {
                case .original(let rate):
                    Double(masterFrames) / Double(max(1, rate))
                case .share(let speed, _):
                    Double(ShareExporter.frames(from: masterFrames, speed: speed, away: away ?? .none))
                        / Double(ShareExporter.framesPerSecond)
                }
            }
        }

        public let url: URL
        public let kind: Kind
        /// 1 for `timelapse-60fps.mov`, 2 for `timelapse-60fps-2.mov`, and so on.
        public let attempt: Int
        /// False for a copy that was cut off before it was finished: it cannot be played.
        public let isComplete: Bool
        /// False for a re-timed copy from before copies kept their keyframes and asked for
        /// full-rate playback: Apple's players slow its middle down at 85 fps and up, and
        /// scrubbing it shows broken frames.
        public let isCurrent: Bool

        public var isPlayable: Bool { isComplete && isCurrent }
    }

    /// How many copies `copies(in:)` has examined (opened to check its index) since launch: a
    /// test reads it to see that a refresh examines each copy once.
    package static let examinedCopies = OSAllocatedUnfairLock(initialState: 0)

    public static func copies(in folder: SessionFolder) -> [Copy] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.url.path)) ?? []
        return names.compactMap { name in
            guard let (kind, attempt) = parseCopyName(name) else { return nil }
            let url = folder.url.appendingPathComponent(name)
            examinedCopies.withLock { $0 += 1 }
            let current: Bool
            switch kind {
            case .original: current = isCurrent(copy: url)
            case .share: current = isCurrent(shareCopy: url)
            }
            return Copy(url: url, kind: kind, attempt: attempt,
                        isComplete: isComplete(movie: url), isCurrent: current)
        }
    }

    /// The newest complete, current copy of this kind, if there is one.
    public static func playableCopy(in folder: SessionFolder, kind: Copy.Kind) -> URL? {
        copies(in: folder)
            .filter { $0.kind == kind && $0.isPlayable }
            .max { $0.attempt < $1.attempt }?.url
    }

    /// The first copy name of this kind that is not taken. An unfinished or outdated copy
    /// keeps its name, so a new attempt gets the next one instead of replacing it.
    public static func nextCopyURL(in folder: SessionFolder, kind: Copy.Kind) -> URL {
        var attempt = 1
        while true {
            let url = folder.url.appendingPathComponent(copyName(kind, attempt: attempt))
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            attempt += 1
        }
    }

    // MARK: Sessions

    /// Where one copy made of several recordings goes: a folder beside the recordings. It
    /// holds no master, so it is never listed as a recording.
    public static let sessionsFolderName = "Sessions"

    public static func sessionsFolder(in root: URL = standardRoot) -> URL {
        root.appendingPathComponent(sessionsFolderName, isDirectory: true)
    }

    /// "session-2026-12-09_09-05-12-3-clips-1080p-120x.mp4": named for the first recording,
    /// how many there are, and the copy's height and speed; "-2" and so on for another try.
    public static func sessionName(first: String, clips: Int, speed: ShareExporter.Speed, height: Int, attempt: Int = 1) -> String {
        let stem = "session-\(first)-\(clips)-\(clips == 1 ? "clip" : "clips")-\(height)p-\(speed.rawValue)x"
        return attempt == 1 ? "\(stem).mp4" : "\(stem)-\(attempt).mp4"
    }

    /// The first free name for a session copy in `folder`. Nothing is created: an earlier
    /// copy keeps its name, so a new one gets the next instead of replacing it.
    public static func newSessionURL(
        in folder: URL, first: String, clips: Int, speed: ShareExporter.Speed, height: Int
    ) -> URL {
        var attempt = 1
        while true {
            let url = folder.appendingPathComponent(sessionName(first: first, clips: clips, speed: speed, height: height, attempt: attempt))
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            attempt += 1
        }
    }

    public static func copyName(_ kind: Copy.Kind, attempt: Int = 1) -> String {
        let (stem, type): (String, String)
        switch kind {
        case .original(let rate): (stem, type) = ("timelapse-\(rate)fps", "mov")
        case .share(let speed, let height): (stem, type) = ("share-\(height)p-\(speed.rawValue)x", "mp4")
        }
        return attempt == 1 ? "\(stem).\(type)" : "\(stem)-\(attempt).\(type)"
    }

    static func parseCopyName(_ name: String) -> (kind: Copy.Kind, attempt: Int)? {
        let kind: Copy.Kind
        let number: Substring?
        if let match = name.wholeMatch(of: /timelapse-([0-9]{1,3})fps(?:-([0-9]{1,4}))?\.mov/) {
            guard let rate = Int(match.1), rate > 0 else { return nil }
            (kind, number) = (.original(framesPerSecond: rate), match.2)
        } else if let match = name.wholeMatch(of: /share-([0-9]{3,4})p-([0-9]{2,3})x(?:-([0-9]{1,4}))?\.mp4/) {
            guard let height = Int(match.1), ShareExporter.Preset.heights.contains(height),
                  let speed = Int(match.2).flatMap(ShareExporter.Speed.init(rawValue:))
            else { return nil }
            (kind, number) = (.share(speed: speed, height: height), match.3)
        } else {
            return nil
        }
        let attempt = number.map { Int($0) ?? 0 } ?? 1
        guard attempt >= 1 else { return nil }
        return (kind, attempt)
    }

    /// "37 s", "2 min 5 s", "1 h 3 min": how long a copy plays, for a menu.
    public static func lengthLabel(seconds: Double) -> String {
        let total = max(1, Int(seconds.rounded()))
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        if hours > 0 { return minutes > 0 ? "\(hours) h \(minutes) min" : "\(hours) h" }
        if minutes > 0 { return rest > 0 ? "\(minutes) min \(rest) s" : "\(minutes) min" }
        return "\(rest) s"
    }

    /// True when the movie file has its index (a top-level `moov` box). A copy cut off
    /// before it was finished has none and will not play. Reads box headers only.
    public static func isComplete(movie url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        return index(of: handle) != nil
    }

    /// The key of the movie metadata `Retimer` writes into every re-timed copy, as the file spells it.
    static let fullRateKey = "com.apple.quicktime.full-frame-rate-playback-intent"

    /// True when a complete re-timed copy carries the full-rate metadata. Copies began to carry it in
    /// the same change that made them keep the master's keyframes, so one check finds a copy
    /// with either fault. Reads the movie's index, not its frames.
    public static func isCurrent(copy url: URL) -> Bool {
        carries(fullRateKey, in: url)
    }

    /// True when a complete share copy says how much time away it left out. Share copies from
    /// before they left anything out play every frame of the walk-aways, so they are not played
    /// again. Reads the movie's index, not its frames.
    public static func isCurrent(shareCopy url: URL) -> Bool {
        carries(ShareExporter.timeAwayMarker, in: url)
    }

    /// True when the movie's index holds `key`, a metadata key or words in its metadata.
    private static func carries(_ key: String, in url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        // An index is a few bytes per frame; one this large is not a copy this app made.
        guard let index = index(of: handle), index.size <= 1 << 28,
              (try? handle.seek(toOffset: index.offset)) != nil,
              let box = try? handle.read(upToCount: Int(index.size))
        else { return false }
        return box.range(of: Data(key.utf8)) != nil
    }

    /// Where the movie's index (its top-level `moov` box) sits, if it has one.
    private static func index(of handle: FileHandle) -> (offset: UInt64, size: UInt64)? {
        guard let end = try? handle.seekToEnd() else { return nil }
        var offset: UInt64 = 0
        while offset + 8 <= end {
            guard (try? handle.seek(toOffset: offset)) != nil,
                  let header = try? handle.read(upToCount: 16), header.count >= 8
            else { return nil }
            let bytes = [UInt8](header)
            func number(_ range: Range<Int>) -> UInt64 { bytes[range].reduce(0) { $0 << 8 | UInt64($1) } }
            let type = String(decoding: bytes[4..<8], as: UTF8.self)
            var size = number(0..<4)
            if size == 1 {
                guard bytes.count >= 16 else { return nil }
                size = number(8..<16)
            } else if size == 0 {
                size = end - offset   // runs to the end of the file
            }
            if type == "moov" { return (offset, min(size, end - offset)) }
            // A box that claims to run past the end of the file ends the search: the file
            // was cut off, or is not a movie. (Adding such a size could also overflow.)
            guard size >= 8, size <= end - offset else { return nil }
            offset += size
        }
        return nil
    }
}
