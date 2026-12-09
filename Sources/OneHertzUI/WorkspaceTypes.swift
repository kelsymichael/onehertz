import CoreGraphics
import Foundation
import OneHertzCore

// Plain values and pure helpers the workspace window's panes share. No view and no model is
// read here, so each is tested with made-up values.

/// The clip the person selected, by recording id. Selection is not kept between launches.
package struct WorkspaceSelection: Equatable, Sendable {
    package var id: Recording.ID?

    package init(_ id: Recording.ID? = nil) {
        self.id = id
    }

    package static let none = WorkspaceSelection()

    /// The selected clip, or nil when nothing is selected or the clip is not in `visible`:
    /// there is no fallback to the first clip.
    package func clip(in visible: [Clip]) -> Clip? {
        guard let id else { return nil }
        return visible.first { $0.recording.id == id }
    }

    package func isSelected(_ recording: Recording) -> Bool {
        id == recording.id
    }

    package mutating func select(_ recording: Recording) {
        id = recording.id
    }

    package mutating func clear() {
        id = nil
    }

    /// Clears the selection when its clip is not in `visible` (filtered out, sorted away,
    /// deleted in Finder). Returns whether it did.
    @discardableResult
    package mutating func clearIfMissing(from visible: [Clip]) -> Bool {
        guard id != nil, clip(in: visible) == nil else { return false }
        id = nil
        return true
    }
}

/// What the search field matches, and the clips and sections it leaves.
package enum WorkspaceSearch {
    /// The words of a query: lowercased, split on white space. Empty for a blank query.
    package static func terms(_ query: String) -> [String] {
        query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
    }

    package static func isActive(_ query: String) -> Bool {
        !terms(query).isEmpty
    }

    /// The text a search reads for a clip: what was on screen, when it started, the folder
    /// name, the display, and the tags. It reads context only: no picture is needed.
    package static func haystack(_ clip: Clip) -> String {
        [clip.headline, clip.title, clip.recording.name, clip.details.displayName ?? "", clip.tags.map(\.text).joined(separator: " ")]
            .joined(separator: " ").lowercased()
    }

    /// The clips that contain every word of `query`, in any case. A blank query keeps all.
    /// `haystack` answers a clip's text; a caller that keeps them ready passes its own.
    package static func filter(_ clips: [Clip], query: String, haystack: (Clip) -> String = { WorkspaceSearch.haystack($0) }) -> [Clip] {
        let terms = terms(query)
        guard !terms.isEmpty else { return clips }
        return clips.filter { clip in
            let text = haystack(clip)
            return terms.allSatisfy { text.contains($0) }
        }
    }

    /// The sections with only the clips that match, the empty ones gone. While searching,
    /// brief clips are not folded away: a match is always shown. A blank query changes nothing.
    package static func filter(
        _ sections: [ClipSection], query: String, haystack: (Clip) -> String = { WorkspaceSearch.haystack($0) }
    ) -> [ClipSection] {
        guard isActive(query) else { return sections }
        return sections.compactMap { section in
            let clips = filter(section.clips, query: query, haystack: haystack)
            guard !clips.isEmpty else { return nil }
            return ClipSection(
                id: section.id, day: section.day, title: section.title,
                total: section.day == nil ? nil : ClipSection.total(clips), clips: clips, folded: [])
        }
    }

    /// The clips a person can see: every clip of the sections, less the folded ones of a day
    /// whose short clips are not opened out (`unfolded` holds the days that are).
    package static func visible(_ sections: [ClipSection], unfolded: Set<Date> = []) -> [Clip] {
        sections.flatMap { section in
            section.shown(unfolded: section.day.map(unfolded.contains) ?? false)
        }
    }

    /// "9 clips · 1.05 GB", or "2 of 9 clips · 1.05 GB" while a search leaves some out. Nil
    /// for an empty library.
    package static func summary(visibleCount: Int, recordings: [Recording], query: String) -> String? {
        guard !recordings.isEmpty else { return nil }
        let size = Format.size(recordings.reduce(0) { $0 + $1.bytes })
        if isActive(query), visibleCount != recordings.count {
            return "\(visibleCount) of \(recordings.count) clips · \(size)"
        }
        let count = recordings.count == 1 ? "1 clip" : "\(recordings.count) clips"
        return "\(count) · \(size)"
    }
}

/// Which parts of the workspace window are shown. The sidebar and the inspector are kept
/// between launches; the rest follows from them.
package struct WorkspaceLayout: Equatable, Sendable {
    package var showsSidebar: Bool
    package var showsInspector: Bool

    package init(showsSidebar: Bool = true, showsInspector: Bool = true) {
        self.showsSidebar = showsSidebar
        self.showsInspector = showsInspector
    }

    /// The compact strip under the toolbar (Record, the display, today's total, "Stats & Display").
    package var showsStrip: Bool { !showsSidebar }

    /// The bottom selection bar: only with the inspector hidden and a clip selected.
    package func showsSelectionBar(hasSelection: Bool) -> Bool {
        !showsInspector && hasSelection
    }
}

/// The window's measurements, shared by the panes and the window.
package enum WorkspaceMetrics {
    package static let sidebarWidth: CGFloat = 258
    package static let inspectorWidth: CGFloat = 300
    package static let centreMinimumWidth: CGFloat = 440
    package static let selectionBarHeight: CGFloat = 52
    package static let stripHeight: CGFloat = 47
    package static let toolbarHeight: CGFloat = 44
    /// The clip grid: a card is at least this wide, with this much between cards.
    package static let cardMinimumWidth: CGFloat = 200
    package static let cardGap: CGFloat = 12
    package static let minimumHeight: CGFloat = 560
    package static let defaultWidth: CGFloat = 1240
    package static let defaultHeight: CGFloat = 820
    /// The window's smallest width: every column shown.
    package static var minimumWidth: CGFloat { sidebarWidth + centreMinimumWidth + inspectorWidth }
}

/// What the inspector can play for a clip: a made share copy, never the master.
package struct ClipPlayback: Equatable, Sendable {
    package var url: URL?
    package var kind: RecordingLibrary.Copy.Kind?

    package init(url: URL? = nil, kind: RecordingLibrary.Copy.Kind? = nil) {
        self.url = url
        self.kind = kind
    }

    /// No share copy is made: the inspector shows the picture and offers to make one.
    package static let none = ClipPlayback()

    package var canPlay: Bool { url != nil }

    /// Which made share copy to play: the one at `speed` if it is made, else the made share
    /// copy with the lowest speed (the one with the most frames), else nil. Original copies
    /// are never chosen: a 1 frame a second movie is not a thing to play.
    package static func choose(from playable: Set<RecordingLibrary.Copy.Kind>, speed: ShareExporter.Speed) -> RecordingLibrary.Copy.Kind? {
        let shares = playable.compactMap { kind -> (speed: ShareExporter.Speed, height: Int)? in
            if case .share(let speed, let height) = kind { return (speed, height) }
            return nil
        }
        let exact = shares.filter { $0.speed == speed }
        let pool = exact.isEmpty ? shares : exact
        guard let best = pool.min(by: { ($0.speed.rawValue, -$0.height) < ($1.speed.rawValue, -$1.height) }) else { return nil }
        return .share(speed: best.speed, height: best.height)
    }
}

/// Words about speed and length, computed from the speeds themselves.
package enum WorkspaceText {
    /// "7.5 sec", "30 sec", "1 min", "1 min 30 sec", "1 hr", "2 hr 5 min". Seconds keep a
    /// tenth when they have one.
    package static func duration(_ seconds: Double) -> String {
        let tenths = Int((max(0, seconds) * 10).rounded())
        let whole = tenths / 10
        let (hours, minutes, rest) = (whole / 3600, whole / 60 % 60, whole % 60)
        let fraction = tenths % 10
        var parts: [String] = []
        if hours > 0 { parts.append("\(hours) hr") }
        if minutes > 0 { parts.append("\(minutes) min") }
        if rest > 0 || fraction > 0 || parts.isEmpty {
            parts.append(fraction > 0 ? "\(rest).\(fraction) sec" : "\(rest) sec")
        }
        return parts.joined(separator: " ")
    }

    /// "1 hr → 30 sec": what `recordedSeconds` of recording plays as at `speed` as a share copy.
    /// Computed from the copy's own timing, not tabled.
    package static func speedText(_ speed: ShareExporter.Speed, recordedSeconds: Double = 3600) -> String {
        let kind = RecordingLibrary.Copy.Kind.share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight)
        let plays = kind.seconds(masterFrames: Int(recordedSeconds.rounded()))
        return "\(duration(recordedSeconds)) → \(duration(plays))"
    }

    /// "120×".
    package static func speedName(_ speed: ShareExporter.Speed) -> String {
        "\(speed.rawValue)×"
    }

    /// The sidebar's footer: "120× · 3.04 GB", the share speed and the masters' total size.
    package static func footer(speed: ShareExporter.Speed, bytes: Int) -> String {
        "\(speedName(speed)) · \(Format.size(bytes))"
    }

    /// "Today at 9:58 AM · Built-in Display", under the inspector's title.
    package static func subtitle(for clip: Clip, now: Date = Date(), calendar: Calendar = .current) -> String {
        var parts: [String] = []
        if let created = clip.recording.created {
            let day = Format.dayTitle(calendar.startOfDay(for: created), now: now, calendar: calendar)
            parts.append("\(day) at \(Format.time(created))")
        } else {
            parts.append(clip.recording.name)
        }
        if let display = clip.details.displayName, !display.isEmpty { parts.append(display) }
        return parts.joined(separator: " · ")
    }

    /// "1,234 frames": the "Source Frames" figure.
    package static func sourceFrames(for clip: Clip) -> String {
        guard let frames = clip.recording.summary?.frames else {
            return clip.recording.isInProgress ? "Recording…" : "—"
        }
        return frames == 1 ? "1 frame" : "\(frames.formatted()) frames"
    }

    /// "~37 sec MP4": the "Estimated Output" figure. A share copy leaves out time away.
    package static func estimatedOutput(for clip: Clip, speed: ShareExporter.Speed) -> String {
        guard !clip.recording.isInProgress, let frames = clip.recording.summary?.frames else { return "—" }
        let kind = RecordingLibrary.Copy.Kind.share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight)
        return "~\(duration(kind.seconds(masterFrames: frames, away: clip.recording.away))) MP4"
    }

    /// "00:01", "01:23", "1:02:03": the player's clock.
    package static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%02d:%02d", minutes, rest)
    }

    /// The label of the Export button. While a copy of this recording is being made it names
    /// the kind in flight, whatever speed is selected now.
    package static func exportTitle(
        speed: ShareExporter.Speed, export: (kind: RecordingLibrary.Copy.Kind, fraction: Double)?, isMade: Bool
    ) -> String {
        if let export {
            let name: String
            switch export.kind {
            case .share(let speed, _): name = speedName(speed)
            case .original: name = "full-size"
            }
            return "Exporting \(name) \(Int((export.fraction * 100).rounded()))%"
        }
        return isMade ? "Open \(speedName(speed))" : "Export \(speedName(speed))"
    }

    /// "Show in Finder to Delete…": the recording's folder is shown, never deleted.
    package static let showInFinderToDeleteTitle = "Show in Finder to Delete…"
    package static let showInFinderToDeleteHelp =
        "Show this recording's folder in Finder. OneHertz never deletes a file: delete it there."
}
