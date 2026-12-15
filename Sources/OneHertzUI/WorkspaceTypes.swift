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
    /// The order the person dragged several selected clips into, for the one video; empty
    /// while it is the order they were recorded. A plain click, a ⇧-click and `clear` let
    /// go of it; a ⌘-click keeps it. Session state, never kept.
    package private(set) var order: [Recording.ID] = []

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
        order = []
    }

    /// The person's order for the one video: `ids` as dragged, or empty for the recorded order.
    package mutating func reorder(_ ids: [Recording.ID]) {
        order = ids.filter(self.ids.contains)
    }

    /// A ⌘-click: the clip joins the selection, or leaves it.
    package mutating func toggle(_ recording: Recording) {
        ids.formSymmetricDifference([recording.id])
        anchor = recording.id
        order.removeAll { !ids.contains($0) }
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
        order = []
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
        order = []
    }

    /// Lets go of every selected clip that is not in `visible` (filtered out, folded away,
    /// deleted in Finder). Returns whether it did.
    @discardableResult
    package mutating func clearIfMissing(from visible: [Clip]) -> Bool {
        guard !ids.isEmpty else { return false }
        let kept = ids.intersection(visible.map(\.recording.id))
        guard kept != ids else { return false }
        ids = kept
        order.removeAll { !kept.contains($0) }
        if let anchor, !kept.contains(anchor) { self.anchor = nil }
        return true
    }
}

/// Several selected clips, as the inspector and the selection bar show them: how many, how
/// long, which go into one video and in what order, and the words for it.
package struct SeveralClips {
    /// The selected clips, in the order shown.
    package let clips: [Clip]
    /// The clips one video can hold, in the order it plays: oldest first, or the order the
    /// person dragged them into. Recordings that are not in progress and have a length (a
    /// cut-off one that `Recovery` could read counts).
    package let usable: [Clip]
    /// Whether the play order is the person's and differs from the order recorded.
    package let isCustomOrder: Bool
    /// The rest: a recording in progress, or one cut off with nothing to read back.
    package let leftOut: [Clip]

    /// `order` is the person's order (`WorkspaceSelection.order`): the clips it names come
    /// first, as it has them, and any it does not name follow, oldest first.
    package init(_ clips: [Clip], order: [Recording.ID] = []) {
        self.clips = clips
        let (usable, leftOut) = (clips.filter(Self.isUsable), clips.filter { !Self.isUsable($0) })
        let recorded = usable.sorted {
            ($0.recording.created ?? .distantPast, $0.recording.name) < ($1.recording.created ?? .distantPast, $1.recording.name)
        }
        let place = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let arranged = order.isEmpty ? recorded
            : recorded.filter { place[$0.recording.id] != nil }.sorted { place[$0.recording.id]! < place[$1.recording.id]! }
                + recorded.filter { place[$0.recording.id] == nil }
        self.usable = arranged
        self.isCustomOrder = arranged.map(\.recording.id) != recorded.map(\.recording.id)
        self.leftOut = leftOut
    }

    /// The usable clips' ids after the one at `from` is moved to `to`: what a drag hands back.
    package func moved(from: Int, to: Int) -> [Recording.ID] {
        let ids = usable.map(\.recording.id)
        guard ids.indices.contains(from), ids.indices.contains(to), from != to else { return ids }
        var rest = ids.enumerated().filter { $0.offset != from }.map(\.element)
        rest.insert(ids[from], at: to)
        return rest
    }

    /// Whether every usable clip is already a favorite.
    package var allAreFavorites: Bool { !usable.isEmpty && usable.allSatisfy(\.isFavorite) }

    /// The one favorite button's words: "Mark 3 as Favorites", or "Remove 3 from Favorites" when
    /// all of them already are. Nil with no usable clip.
    package var favoriteTitle: String? {
        guard !usable.isEmpty else { return nil }
        return allAreFavorites ? "Remove \(usable.count) from Favorites" : "Mark \(usable.count) as Favorites"
    }

    static func isUsable(_ clip: Clip) -> Bool { !clip.recording.isInProgress && clip.recording.summary != nil }

    /// What "Export as One Video" is handed; empty with fewer than two usable clips.
    package var recordings: [Recording] { usable.count >= 2 ? usable.map(\.recording) : [] }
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
        if isCustomOrder { return Self.customOrderNote }
        return leftOut.isEmpty ? Self.orderNote : Self.leftOutNote
    }

    package static let customOrderNote = "In your order"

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

    /// One clip's part of the one video, as the inspector's strip draws it.
    package struct Segment: Identifiable {
        package let id: Recording.ID
        /// Its place in the video, from 1.
        package let number: Int
        /// The app that led the clip (the strip's colour); nil until its context is read.
        package let app: String?
        /// Its share of the video's playing time, 0 to 1. Time away is left out, as in the video.
        package let fraction: Double
        /// "1. Figma · Menubar UI · 2 min · 38% of the video".
        package let help: String
    }

    /// The usable clips in play order, each with its share of the video. Shares are equal
    /// when no clip has a frame to count.
    package func sequence(speed: ShareExporter.Speed) -> [Segment] { Self.sequence(of: usable, speed: speed) }

    /// The same for any clips, in the order given (a made video's own order).
    package static func sequence(of usable: [Clip], speed: ShareExporter.Speed) -> [Segment] {
        let kind = RecordingLibrary.Copy.Kind.share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight)
        let seconds = usable.map { kind.seconds(masterFrames: $0.recording.summary?.frames ?? 0, away: $0.recording.away) }
        let total = seconds.reduce(0, +)
        return usable.enumerated().map { index, clip in
            let fraction = total > 0 ? seconds[index] / total : 1 / Double(usable.count)
            let percent = Int((fraction * 100).rounded())
            let share = percent < 1 ? "under 1% of the video" : "\(percent)% of the video"
            let parts = ["\(index + 1). \(clip.headline)", clip.recordedLength, share].compactMap { $0 }
            return Segment(
                id: clip.recording.id, number: index + 1, app: clip.details.apps.first, fraction: fraction,
                help: parts.joined(separator: " · "))
        }
    }

    /// How wide each segment is drawn in a strip `width` wide: its share of the room, but
    /// never under `minimum`, so a clip of a few seconds can still be seen and pointed at.
    /// With more clips than the minimum has room for, they share the strip equally with no gaps.
    package static func widths(
        _ fractions: [Double], in width: CGFloat, spacing: CGFloat = 2, minimum: CGFloat = 4
    ) -> (widths: [CGFloat], spacing: CGFloat) {
        let count = CGFloat(fractions.count)
        guard count > 0, width > 0 else { return ([], spacing) }
        let room = width - spacing * (count - 1)
        guard room >= minimum * count else { return (Array(repeating: width / count, count: fractions.count), 0) }
        // Clips at the minimum take their room first; the rest share what is left by length.
        var fixed = Set<Int>()
        while true {
            let free = room - minimum * CGFloat(fixed.count)
            let share = fractions.enumerated().filter { !fixed.contains($0.offset) }.reduce(0) { $0 + $1.element }
            let small = fractions.indices.filter { !fixed.contains($0) && (share > 0 ? CGFloat(fractions[$0] / share) * free : 0) < minimum }
            if small.isEmpty || fixed.count + small.count == fractions.count {
                if fixed.count + small.count == fractions.count, share <= 0 {
                    return (Array(repeating: room / count, count: fractions.count), spacing)
                }
                return (fractions.indices.map { fixed.contains($0) ? minimum : max(minimum, CGFloat(fractions[$0] / share) * free) }, spacing)
            }
            fixed.formUnion(small)
        }
    }

    /// The button's words: the title, or how far the video of these clips has got.
    package func buttonTitle(session: SessionExport?, existing: SessionCopy? = nil) -> String {
        if existing != nil { return SessionText.openTitle }
        if let session, isMaking(session) { return SessionText.progress(session.fraction) }
        return SessionText.title
    }

    /// The video already made of exactly these clips, in this order, at `speed`.
    package func existing(speed: ShareExporter.Speed, in sessions: [SessionCopy]) -> SessionCopy? {
        SessionMatch.existing(for: recordings, speed: speed, in: sessions)
    }

    package func isMaking(_ session: SessionExport?) -> Bool {
        guard let session, canExport else { return false }
        return session.recordings == Set(recordings.map(\.id))
    }

    /// Off with too few usable clips and while any one video is being made.
    /// A made video opens whatever else is being made.
    package func isDisabled(session: SessionExport?, existing: SessionCopy? = nil) -> Bool {
        existing != nil ? false : !canExport || session != nil
    }

    package func help(speed: ShareExporter.Speed, session: SessionExport?, existing: SessionCopy? = nil) -> String {
        if let existing { return SessionText.openHelp(count: recordings.count, speed: existing.speed) }
        if !canExport { return Self.tooFewNote }
        if session != nil { return isMaking(session) ? SessionText.progress(session?.fraction ?? 0) : SessionText.busyHelp }
        return SessionText.help(count: recordings.count, speed: speed, custom: isCustomOrder)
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

/// The typed filters beside the search field: chips for apps, day, length, display, states
/// and agent input. A clip passes when it matches any chip of each kind that has one (an app
/// by exact name, never a substring) and meets every chosen state; with the query's words, all of them. Session state, never kept.
package struct ClipFilters: Equatable, Hashable, Sendable {
    /// A property of a clip a chip asks for. Each is a kind of its own, so two together
    /// both have to hold.
    package enum State: String, CaseIterable, Hashable, Sendable {
        case hasCopy, notClosed

        package var title: String {
            switch self {
            case .hasCopy: "Has copy"
            case .notClosed: "Not closed"
            }
        }

        package func matches(_ clip: Clip) -> Bool {
            switch self {
            case .hasCopy: !clip.made.isEmpty
            case .notClosed: clip.tags.contains { $0.kind == .warning }
            }
        }
    }

    /// When a recording started, against the calendar's start of today (never the moment).
    package enum Day: String, CaseIterable, Hashable, Sendable {
        case today, yesterday, lastWeek

        package var title: String {
            switch self {
            case .today: "Today"
            case .yesterday: "Yesterday"
            case .lastWeek: "Last 7 days"
            }
        }

        /// Today and the six days before it; yesterday is the one day before today.
        package func matches(_ created: Date?, startOfToday: Date, calendar: Calendar) -> Bool {
            guard let created else { return false }
            let started = calendar.startOfDay(for: created)
            guard let ago = calendar.dateComponents([.day], from: started, to: startOfToday).day, ago >= 0 else { return false }
            switch self {
            case .today: return ago == 0
            case .yesterday: return ago == 1
            case .lastWeek: return ago <= 6
            }
        }
    }

    /// How long the recording ran. A recording in progress, or with no length, has none.
    package enum Length: String, CaseIterable, Hashable, Sendable {
        case underMinute, medium, over

        package var title: String {
            switch self {
            case .underMinute: "Under 1 min"
            case .medium: "1–30 min"
            case .over: "Over 30 min"
            }
        }

        package func matches(_ recording: Recording) -> Bool {
            guard !recording.isInProgress, let seconds = recording.summary?.seconds else { return false }
            switch self {
            case .underMinute: return seconds < 60
            case .medium: return seconds >= 60 && seconds <= 1800
            case .over: return seconds > 1800
            }
        }
    }

    /// One chip as drawn: its words, and what taking it off does.
    package enum Chip: Equatable, Hashable, Sendable {
        case app(String)
        case day(Day)
        case length(Length)
        case display(String)
        case state(State)
        case agentInput

        package static let agentTitle = "Agent input"

        package var title: String {
            switch self {
            case .app(let name): name
            case .day(let day): day.title
            case .length(let length): length.title
            case .display(let name): name
            case .state(let state): state.title
            case .agentInput: Self.agentTitle
            }
        }
    }

    package var apps: Set<String>
    package var states: Set<State>
    package var days: Set<Day>
    package var lengths: Set<Length>
    package var displays: Set<String>
    package var agentInput: Bool

    package init(
        apps: Set<String> = [], states: Set<State> = [], days: Set<Day> = [], lengths: Set<Length> = [],
        displays: Set<String> = [], agentInput: Bool = false
    ) {
        self.apps = apps
        self.states = states
        self.days = days
        self.lengths = lengths
        self.displays = displays
        self.agentInput = agentInput
    }

    package var isEmpty: Bool {
        apps.isEmpty && states.isEmpty && days.isEmpty && lengths.isEmpty && displays.isEmpty && !agentInput
    }

    /// Whether a chip needs a clip's context (apps, display, hands) read: length and day
    /// come from the recording itself. The states keep the one round of asks.
    package var needsContext: Bool {
        !apps.isEmpty || !states.isEmpty || !displays.isEmpty || agentInput
    }

    /// The chips in the order drawn: apps, day, length, display (each by name or in menu
    /// order), then the states, then agent input.
    package var chips: [Chip] {
        func byName(_ names: Set<String>) -> [String] { names.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
        return byName(apps).map(Chip.app)
            + Day.allCases.filter(days.contains).map(Chip.day)
            + Length.allCases.filter(lengths.contains).map(Chip.length)
            + byName(displays).map(Chip.display)
            + State.allCases.filter(states.contains).map(Chip.state)
            + (agentInput ? [Chip.agentInput] : [])
    }

    /// `startOfToday` and `calendar` are the day chips' reference; the derive key carries both.
    package func matches(_ clip: Clip, startOfToday: Date? = nil, calendar: Calendar = .current) -> Bool {
        if !apps.isEmpty, apps.isDisjoint(with: clip.details.apps) { return false }
        if !days.isEmpty {
            let today = startOfToday ?? calendar.startOfDay(for: Date())
            guard days.contains(where: { $0.matches(clip.recording.created, startOfToday: today, calendar: calendar) }) else { return false }
        }
        if !lengths.isEmpty, !lengths.contains(where: { $0.matches(clip.recording) }) { return false }
        if !displays.isEmpty {
            guard let name = clip.details.displayName, displays.contains(name) else { return false }
        }
        if agentInput {
            guard let hands = clip.details.hands, hands.seconds(.agent) > 0 else { return false }
        }
        return states.allSatisfy { $0.matches(clip) }
    }

    package mutating func toggle(app name: String) {
        if apps.contains(name) { apps.subtract([name]) } else { apps.insert(name) }
    }

    package mutating func toggle(_ state: State) {
        if states.contains(state) { states.subtract([state]) } else { states.insert(state) }
    }

    /// Puts a chip on, or takes it off if it is on.
    package mutating func toggle(_ chip: Chip) {
        if chips.contains(chip) { takeOff(chip) } else { putOn(chip) }
    }

    private mutating func putOn(_ chip: Chip) {
        switch chip {
        case .app(let name): apps.insert(name)
        case .day(let day): days.insert(day)
        case .length(let length): lengths.insert(length)
        case .display(let name): displays.insert(name)
        case .state(let state): states.insert(state)
        case .agentInput: agentInput = true
        }
    }

    package mutating func takeOff(_ chip: Chip) {
        switch chip {
        case .app(let name): apps.subtract([name])
        case .day(let day): days.subtract([day])
        case .length(let length): lengths.subtract([length])
        case .display(let name): displays.subtract([name])
        case .state(let state): states.subtract([state])
        case .agentInput: agentInput = false
        }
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
            clip.headline, clip.automaticHeadline, clip.details.apps.joined(separator: " "), clip.title, clip.recording.name,
            clip.details.displayName ?? "", clip.tags.map(\.text).joined(separator: " "),
        ]
        .joined(separator: " ").lowercased()
    }

    /// Whether anything narrows the list: a word in the query or a chip.
    package static func isActive(_ query: String, filters: ClipFilters) -> Bool {
        isActive(query) || !filters.isEmpty
    }

    /// Whether the list now depends on clips' context: a word, or a chip that reads it.
    /// Length and day chips alone do not.
    package static func needsContext(_ query: String, filters: ClipFilters) -> Bool {
        isActive(query) || filters.needsContext
    }

    /// The clips that contain every word of `query`, in any case, and pass every chip of
    /// `filters`. A blank query and no chips keep all. `haystack` answers a clip's text; a
    /// caller that keeps them ready passes its own.
    package static func filter(
        _ clips: [Clip], query: String, filters: ClipFilters = ClipFilters(),
        startOfToday: Date? = nil, calendar: Calendar = .current,
        haystack: (Clip) -> String = { WorkspaceSearch.haystack($0) }
    ) -> [Clip] {
        let terms = terms(query)
        guard !terms.isEmpty || !filters.isEmpty else { return clips }
        return clips.filter { clip in
            guard filters.matches(clip, startOfToday: startOfToday, calendar: calendar) else { return false }
            guard !terms.isEmpty else { return true }
            let text = haystack(clip)
            return terms.allSatisfy { text.contains($0) }
        }
    }

    /// The sections with only the clips that match, the empty ones gone. While searching,
    /// brief clips are not folded away: a match is always shown. A blank query and no chips
    /// change nothing.
    package static func filter(
        _ sections: [ClipSection], query: String, filters: ClipFilters = ClipFilters(),
        startOfToday: Date? = nil, calendar: Calendar = .current, favoritesOnly: Bool = false, projectID: String? = nil,
        haystack: (Clip) -> String = { WorkspaceSearch.haystack($0) }
    ) -> [ClipSection] {
        guard isActive(query, filters: filters) || favoritesOnly || projectID != nil else { return sections }
        return sections.compactMap { section in
            var clips = section.clips
            if favoritesOnly { clips = clips.filter(\.isFavorite) }
            if let projectID { clips = clips.filter { $0.recording.notes?.project == projectID } }
            clips = filter(clips, query: query, filters: filters, startOfToday: startOfToday, calendar: calendar, haystack: haystack)
            guard !clips.isEmpty else { return nil }
            return ClipSection(
                id: section.id, day: section.day, title: section.title,
                total: section.day == nil ? nil : ClipSection.total(clips), clips: clips, folded: [])
        }
    }

    /// The clips a person can see: every clip of the sections, less the folded ones of a day
    /// whose short clips are not opened out (`unfolded` holds the days that are).
    /// `everyClip` is the list layout, whose table has a row for the folded ones too.
    package static func visible(_ sections: [ClipSection], unfolded: Set<Date> = [], everyClip: Bool = false) -> [Clip] {
        sections.flatMap { section in
            section.shown(unfolded: everyClip || (section.day.map(unfolded.contains) ?? false))
        }
    }

    /// "9 clips · 1.05 GB", or "2 of 9 clips · 1.05 GB" while a search leaves some out. Nil
    /// for an empty library.
    package static func summary(
        visibleCount: Int, recordings: [Recording], query: String, filters: ClipFilters = ClipFilters()
    ) -> String? {
        guard !recordings.isEmpty else { return nil }
        let size = Format.size(recordings.reduce(0) { $0 + $1.bytes })
        if isActive(query, filters: filters), visibleCount != recordings.count {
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

/// What the left panel has chosen for the centre column: every clip, or the videos made of
/// several clips. Kept for the session only, like the selection.
package enum LibraryScope: Hashable, Sendable {
    case all, favorites, madeVideos
    /// The clips of one project, by its id.
    case project(String)

    /// The rows the sidebar always has, in order.
    package static let fixed: [LibraryScope] = [.all, .favorites, .madeVideos]

    package var title: String {
        switch self {
        case .all: "All Clips"
        case .favorites: "Favorites"
        case .madeVideos: "Made Videos"
        case .project: "Project"
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.stack"
        case .favorites: "star"
        case .madeVideos: "film.stack"
        case .project: "circle.fill"
        }
    }

    var help: String {
        switch self {
        case .all: "Every recording, by day"
        case .favorites: "The recordings you marked to keep"
        case .madeVideos: "The videos made of several clips, newest first"
        case .project: "The recordings you put in this project"
        }
    }

    /// What ⌘1 to ⌘9 go to, in order: the fixed rows, then the first projects of the list.
    /// A project's number is its place in the list, so it moves when the list does.
    package static func places(projects: [ProjectList.Project]) -> [LibraryScope] {
        Array((fixed + projects.map { .project($0.id) }).prefix(placeLimit))
    }

    package static let placeLimit = 9

    /// "⌘2" for the scope a number key goes to; nil for a project past the ninth place.
    func keys(in projects: [ProjectList.Project]) -> String? {
        Self.places(projects: projects).firstIndex(of: self).map { "⌘\($0 + 1)" }
    }

    /// The row's help with its key: "Every recording, by day (⌘1)".
    func help(in projects: [ProjectList.Project]) -> String {
        keys(in: projects).map { "\(help) (\($0))" } ?? help
    }

    /// The project's id, for a project scope.
    var projectID: String? {
        if case .project(let id) = self { return id }
        return nil
    }

    /// The scope as drawn: a project that is no longer in the list is All Clips.
    func resolved(in projects: [ProjectList.Project]) -> LibraryScope {
        guard let id = projectID else { return self }
        return projects.contains { $0.id == id } ? self : .all
    }
}

/// What the library takes on disk, as far as the listing already knows it: the masters and
/// the made videos. The copies inside a recording's folder are not sized by the listing,
/// so they are not counted, and the panel says so.
package struct LibraryFootprint: Equatable, Sendable {
    package var masters: Int
    package var madeVideos: Int

    package init(masters: Int = 0, madeVideos: Int = 0) {
        self.masters = masters
        self.madeVideos = madeVideos
    }

    package init(recordings: [Recording], sessions: [SessionCopy]) {
        self.init(masters: recordings.reduce(0) { $0 + $1.bytes }, madeVideos: sessions.reduce(0) { $0 + $1.bytes })
    }

    package var total: Int { masters + madeVideos }

    /// "Masters 3.04 GB · made videos 120 MB"; the masters alone when no video is made.
    package var breakdown: String {
        madeVideos > 0 ? "Masters \(Format.size(masters)) · made videos \(Format.size(madeVideos))" : "Masters only"
    }

    package static let title = "Library Footprint"
    package static let help = "The masters and the made videos. Copies inside a recording's folder are not counted."
}

/// The window's measurements, shared by the panes and the window.
package enum WorkspaceMetrics {
    package static let sidebarWidth: CGFloat = 240
    /// From this width the capture controls sit in the toolbar's own row; under it they
    /// take a row of their own below it. A fixed width, not "when it fits": what the row
    /// holds grows when a recording starts, and the header must not jump then.
    /// `theCaptureControlsFitTheToolbarFromTheOneRowWidth` holds it to the widest state.
    package static let oneRowHeaderWidth: CGFloat = 900
    package static let inspectorWidth: CGFloat = 300
    package static let centreMinimumWidth: CGFloat = 440
    package static let selectionBarHeight: CGFloat = 60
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

    /// The sidebar's footer: "3.04 GB", the masters' total size.
    package static func footer(bytes: Int) -> String {
        Format.size(bytes)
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
