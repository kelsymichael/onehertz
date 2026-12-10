import CoreGraphics
import Foundation
import OneHertzCore

// Plain values and pure helpers the workspace window's panes share. No view and no model is
// read here, so each is tested with made-up values.

/// The clips the person selected, by recording id: one by a click, several by ⌘-click and
/// ⇧-click. Selection is not kept between launches.
package struct WorkspaceSelection: Equatable, Sendable {
    package private(set) var ids: Set<Recording.ID>
    /// Where a ⇧-click's range starts: the clip of the last click or ⌘-click.
    package private(set) var anchor: Recording.ID?

    package init(_ id: Recording.ID? = nil) {
        ids = id.map { [$0] } ?? []
        anchor = id
    }

    /// Several clips, as a tool draws them; the range starts at the last.
    package init(ids: [Recording.ID]) {
        self.ids = Set(ids)
        anchor = ids.last
    }

    package static let none = WorkspaceSelection()

    /// The one selected clip's id; nil with none selected and with several.
    package var id: Recording.ID? { ids.count == 1 ? ids.first : nil }

    /// What a click on a clip does, by the keys held: ⌘ adds or removes the clip, ⇧ selects
    /// from the last clicked clip to this one, neither selects this clip alone.
    package enum Click: Equatable, Sendable {
        case only, toggle, range

        package static func kind(command: Bool, shift: Bool) -> Click {
            command ? .toggle : (shift ? .range : .only)
        }
    }

    /// The one selected clip, or nil when none or several are selected or the clip is not
    /// in `visible`: there is no fallback to the first clip.
    package func clip(in visible: [Clip]) -> Clip? {
        guard let id else { return nil }
        return visible.first { $0.recording.id == id }
    }

    /// Every selected clip in `visible`, in its order.
    package func clips(in visible: [Clip]) -> [Clip] {
        ids.isEmpty ? [] : visible.filter { ids.contains($0.recording.id) }
    }

    package func isSelected(_ recording: Recording) -> Bool {
        ids.contains(recording.id)
    }

    package mutating func select(_ recording: Recording) {
        ids = [recording.id]
        anchor = recording.id
    }

    /// A ⌘-click: the clip joins the selection, or leaves it.
    package mutating func toggle(_ recording: Recording) {
        ids.formSymmetricDifference([recording.id])
        anchor = recording.id
    }

    /// A ⇧-click: every clip from the last clicked one to this one, in the order shown,
    /// replaces the selection. The range still starts where it did, so a second ⇧-click
    /// moves its other end. With no clip to start from it selects this one.
    package mutating func extend(to recording: Recording, in visible: [Recording.ID]) {
        guard let anchor, let from = visible.firstIndex(of: anchor), let to = visible.firstIndex(of: recording.id) else {
            select(recording)
            return
        }
        ids = Set(visible[min(from, to)...max(from, to)])
    }

    package mutating func click(_ recording: Recording, _ kind: Click, in visible: [Recording.ID]) {
        switch kind {
        case .only: select(recording)
        case .toggle: toggle(recording)
        case .range: extend(to: recording, in: visible)
        }
    }

    package mutating func clear() {
        ids = []
        anchor = nil
    }

    /// Lets go of every selected clip that is not in `visible` (filtered out, folded away,
    /// deleted in Finder). Returns whether it did.
    @discardableResult
    package mutating func clearIfMissing(from visible: [Clip]) -> Bool {
        guard !ids.isEmpty else { return false }
        let kept = ids.intersection(visible.map(\.recording.id))
        guard kept != ids else { return false }
        ids = kept
        if let anchor, !kept.contains(anchor) { self.anchor = nil }
        return true
    }
}

/// Several selected clips, as the inspector and the selection bar show them: how many, how
/// long, which go into one video and in what order, and the words for it.
package struct SeveralClips {
    /// The selected clips, in the order shown.
    package let clips: [Clip]
    /// The clips one video can hold, oldest first, the order it plays: recordings that are
    /// not in progress and have a length (a cut-off one that `Recovery` could read counts).
    package let usable: [Clip]
    /// The rest: a recording in progress, or one cut off with nothing to read back.
    package let leftOut: [Clip]

    package init(_ clips: [Clip]) {
        self.clips = clips
        let (usable, leftOut) = (clips.filter(Self.isUsable), clips.filter { !Self.isUsable($0) })
        self.usable = usable.sorted {
            ($0.recording.created ?? .distantPast, $0.recording.name) < ($1.recording.created ?? .distantPast, $1.recording.name)
        }
        self.leftOut = leftOut
    }

    static func isUsable(_ clip: Clip) -> Bool { !clip.recording.isInProgress && clip.recording.summary != nil }

    /// What "Export as One Video" is handed; empty with fewer than two usable clips.
    package var recordings: [Recording] { SessionText.recordings(clips) }
    package var canExport: Bool { !recordings.isEmpty }

    /// "3 clips".
    package var title: String { "\(clips.count) clips" }

    /// How long the usable clips ran, together.
    package var recordedSeconds: Double { usable.reduce(0) { $0 + ($1.recording.summary?.seconds ?? 0) } }
    package var recordedLength: String { Format.length(recordedSeconds) }

    /// "2 can be exported" when some are left out, "1 can be exported" and so on; nil when all can.
    package var usableNote: String? {
        leftOut.isEmpty ? nil : "\(usable.count) can be exported"
    }

    /// "3 clips · 1h 12m", or "3 clips · 2 can be exported".
    package var summary: String { "\(title) · \(usableNote ?? recordedLength)" }

    /// Under the summary: why the button is off, what is left out, or the order.
    package var note: String {
        if !canExport { return Self.tooFewNote }
        return leftOut.isEmpty ? Self.orderNote : Self.leftOutNote
    }

    package static let orderNote = "In the order they were recorded"
    package static let leftOutNote = "Only finished recordings go into one video"
    package static let tooFewNote = "One video needs two or more finished recordings"

    /// "~1 min 12 sec MP4": about how long the one video plays. Time away is left out.
    package func estimatedOutput(speed: ShareExporter.Speed) -> String {
        guard canExport else { return "—" }
        let kind = RecordingLibrary.Copy.Kind.share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight)
        let seconds = usable.reduce(0.0) { total, clip in
            total + kind.seconds(masterFrames: clip.recording.summary?.frames ?? 0, away: clip.recording.away)
        }
        return "~\(WorkspaceText.duration(seconds)) MP4"
    }

    /// The button's words: the title, or how far the video of these clips has got.
    package func buttonTitle(session: SessionExport?) -> String {
        if let session, isMaking(session) { return SessionText.progress(session.fraction) }
        return SessionText.title
    }

    package func isMaking(_ session: SessionExport?) -> Bool {
        guard let session, canExport else { return false }
        return session.recordings == Set(recordings.map(\.id))
    }

    /// Off with too few usable clips and while any one video is being made.
    package func isDisabled(session: SessionExport?) -> Bool { !canExport || session != nil }

    package func help(speed: ShareExporter.Speed, session: SessionExport?) -> String {
        if !canExport { return Self.tooFewNote }
        if session != nil { return isMaking(session) ? SessionText.progress(session?.fraction ?? 0) : SessionText.busyHelp }
        return SessionText.help(count: recordings.count, speed: speed)
    }

    /// "Today 9:58 AM", for a clip's row in the list.
    package static func when(_ clip: Clip, now: Date, calendar: Calendar) -> String {
        guard let created = clip.recording.created else { return clip.recording.name }
        return "\(Format.dayTitle(calendar.startOfDay(for: created), now: now, calendar: calendar)) \(Format.time(created))"
    }

    /// Why a clip is left out.
    package static func leftOutReason(_ clip: Clip) -> String {
        clip.recording.isInProgress ? "Recording now" : "Nothing to read"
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

    /// The text a search reads for a clip: what was on screen, the apps it used, when it
    /// started, the folder name, the display, and the tags. It reads context only: no
    /// picture is needed.
    package static func haystack(_ clip: Clip) -> String {
        [
            clip.headline, clip.details.apps.joined(separator: " "), clip.title, clip.recording.name,
            clip.details.displayName ?? "", clip.tags.map(\.text).joined(separator: " "),
        ]
        .joined(separator: " ").lowercased()
    }

    /// Whether the query is this app's name and nothing else, in any case: the filter a
    /// click on the app's row sets.
    package static func isFilter(_ query: String, app name: String) -> Bool {
        let words = terms(name)
        return !words.isEmpty && terms(query) == words
    }

    /// The listed app the query filters by, if it is exactly one's name.
    package static func filteredApp(_ query: String, among apps: [SessionContext.App]?) -> String? {
        guard isActive(query) else { return nil }
        return apps?.first { isFilter(query, app: $0.name) }?.name
    }

    /// The query after a click on an app's row: the app's name, or nothing when the query
    /// was already that name.
    package static func toggled(_ query: String, app name: String) -> String {
        isFilter(query, app: name) ? "" : name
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
///
/// The kept layout is what the person wants. What a window shows is that layout `fitted`
/// to its width: a wanted panel is left out while there is no room for it and comes back
/// when there is; a panel the person closed stays closed at any width.
package struct WorkspaceLayout: Equatable, Sendable {
    package var showsSidebar: Bool
    package var showsInspector: Bool

    package init(showsSidebar: Bool = true, showsInspector: Bool = true) {
        self.showsSidebar = showsSidebar
        self.showsInspector = showsInspector
    }

    /// The compact strip under the toolbar (Record, the display, today's total, "Stats & Display").
    package var showsStrip: Bool { !showsSidebar }

    /// The bottom selection bar: only with the inspector hidden and a clip (or several) selected.
    package func showsSelectionBar(hasSelection: Bool) -> Bool {
        !showsInspector && hasSelection
    }

    /// The narrowest window that shows these columns with the centre at its smallest.
    package var fittingWidth: CGFloat {
        WorkspaceMetrics.centreMinimumWidth
            + (showsSidebar ? WorkspaceMetrics.sidebarWidth : 0)
            + (showsInspector ? WorkspaceMetrics.inspectorWidth : 0)
    }

    /// What a window this wide shows of this layout: the inspector gives way first (the
    /// selection bar stands in), then the sidebar (the strip). It never adds a column.
    package func fitted(to width: CGFloat) -> WorkspaceLayout {
        var shown = self
        if shown.fittingWidth > width { shown.showsInspector = false }
        if shown.fittingWidth > width { shown.showsSidebar = false }
        return shown
    }

    /// The widths at which `fitted` can change its answer, narrowest first.
    package static let breakpoints: [CGFloat] = [
        WorkspaceLayout(showsSidebar: true, showsInspector: false).fittingWidth,
        WorkspaceLayout(showsSidebar: false, showsInspector: true).fittingWidth,
        WorkspaceLayout().fittingWidth,
    ]

    /// A width reduced to the last breakpoint it has passed (0 under the first): `fitted`
    /// answers the same for both, and a window dragged between two breakpoints keeps one value.
    package static func step(for width: CGFloat) -> CGFloat {
        breakpoints.last { $0 <= width } ?? 0
    }

    /// How wide the window must be for a sidebar the person opens to show.
    package static var widthToShowSidebar: CGFloat { WorkspaceLayout(showsSidebar: true, showsInspector: false).fittingWidth }

    /// How wide the window must be for an inspector the person opens to show: with the
    /// sidebar wanted too, wide enough for both, since the inspector gives way first.
    package var widthToShowInspector: CGFloat { WorkspaceLayout(showsSidebar: showsSidebar, showsInspector: true).fittingWidth }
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
    /// The narrowest window that shows every column. The window itself goes down to
    /// `centreMinimumWidth`: narrower than this, wanted panels give way (`WorkspaceLayout.fitted`).
    package static var everyColumnWidth: CGFloat { sidebarWidth + centreMinimumWidth + inspectorWidth }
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
