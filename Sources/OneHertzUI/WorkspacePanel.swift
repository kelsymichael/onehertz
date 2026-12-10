import CoreGraphics
import OneHertzCore
import SwiftUI

/// The whole workspace window as plain values and closures: toolbar, sidebar, clips by day,
/// inspector, and the strip and bar that stand in when the sidebar or the inspector is hidden.
///
/// It owns what the window forgets at quit: the selection, the search, the clip under the
/// pointer, the days whose short clips are opened out, and whether the sidebar shows
/// Preferences. Sidebar and inspector visibility come in as `layout` and go out through
/// `actions.setShowsSidebar` / `setShowsInspector`: that is what the person wants. What is
/// drawn is `shown`, the same fitted to the window's width, and a resize sets neither.
///
/// Values that change every second of a recording (`live`, `livePicture`) are read only
/// inside the `Live…` leaf views; `WorkspaceLiveTests` holds the panel to it.
package struct WorkspacePanel: View {
    let capture: CaptureState
    let preview: CGImage?
    /// Reads a recording's live values; called only by the sidebar's capture views.
    let live: (@MainActor () -> LiveCapture)?
    /// Reads the live preview of a recording in progress; called only by its picture.
    let livePicture: (@MainActor (Recording) -> CGImage?)?
    let notice: RecorderModel.Notice?
    let recordings: [Recording]
    let details: (Recording) -> ClipDetails
    /// The made share copy the inspector can play, answered by the model.
    let playback: (Recording) -> ClipPlayback
    let primary: RecordingLibrary.Copy.Kind
    let exporting: (Recording) -> (kind: RecordingLibrary.Copy.Kind, fraction: Double)?
    let update: UpdateState?
    let settings: MenuSettings
    let layout: WorkspaceLayout
    let actions: MenuActions
    /// Per-app time across the library, for the overview; nil until read.
    let apps: [SessionContext.App]?
    /// The one video being made of several clips, if any.
    let session: SessionExport?
    /// The videos already made of several recordings, newest first.
    let sessions: [SessionCopy]
    /// The moment "today" is counted from, and the calendar: a tool can fix both.
    let now: Date
    let calendar: Calendar
    /// Where the window starts, for a tool that draws one state.
    let initial: Initial
    /// Where every shortcut goes; `body` tells it what each key does now.
    let keys: WorkspaceKeys

    @State private var selection: WorkspaceSelection
    @State private var query: String
    /// The typed filters beside the query: chips for apps and states. Session state.
    @State private var filters: ClipFilters
    @State private var showsPreferences: Bool
    @State private var unfolded: Set<Date> = []
    /// Who is playing a movie: one card or the inspector, never two.
    @State private var playing = PlaybackFocus()
    /// What the library pass produced, kept until one of its inputs changes.
    @State private var cache: WorkspaceDerivedCache
    /// The window's width as the last breakpoint passed (`WorkspaceLayout.step`), so a drag
    /// draws the panel again only when a column comes or goes.
    @State private var widthStep: CGFloat
    /// The window, for growing it when the person opens a panel it has no room for.
    @State private var reach = WindowReach()
    /// The made video the inspector shows; a clip and a made video are never both selected.
    @State private var selectedSession: SessionCopy.ID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var searchFocused: Bool

    /// What a tool sets before drawing: a selection, a search, a hovered clip, Preferences.
    package struct Initial: Sendable {
        package var selected: Recording.ID?
        /// Several selected clips, in the order clicked; used instead of `selected` when not empty.
        package var selectedSeveral: [Recording.ID] = []
        package var query = ""
        package var filters = ClipFilters()
        package var hovered: Recording.ID?
        package var showsPreferences = false
        /// The width the window is drawn at; nil is wide enough for every column.
        package var width: CGFloat?
        /// Draw every day with its short clips out, the fold's row saying "Hide".
        package var unfoldsEveryDay = false
        /// A made video selected in place of a clip, by its id.
        package var selectedSession: SessionCopy.ID?

        package init(
            selected: Recording.ID? = nil, selectedSeveral: [Recording.ID] = [], query: String = "", filters: ClipFilters = ClipFilters(),
            hovered: Recording.ID? = nil, showsPreferences: Bool = false, width: CGFloat? = nil,
            unfoldsEveryDay: Bool = false, selectedSession: SessionCopy.ID? = nil
        ) {
            self.selectedSession = selectedSession
            self.unfoldsEveryDay = unfoldsEveryDay
            self.selected = selected
            self.selectedSeveral = selectedSeveral
            self.query = query
            self.filters = filters
            self.hovered = hovered
            self.showsPreferences = showsPreferences
            self.width = width
        }
    }

    package init(
        capture: CaptureState,
        preview: CGImage? = nil,
        live: (@MainActor () -> LiveCapture)? = nil,
        livePicture: (@MainActor (Recording) -> CGImage?)? = nil,
        notice: RecorderModel.Notice? = nil,
        recordings: [Recording],
        details: @escaping (Recording) -> ClipDetails = { _ in ClipDetails() },
        playback: @escaping (Recording) -> ClipPlayback = { _ in .none },
        primary: RecordingLibrary.Copy.Kind = .standard,
        exporting: @escaping (Recording) -> (kind: RecordingLibrary.Copy.Kind, fraction: Double)? = { _ in nil },
        update: UpdateState?,
        settings: MenuSettings,
        layout: WorkspaceLayout = WorkspaceLayout(),
        actions: MenuActions = MenuActions(),
        initial: Initial = Initial(),
        cache: WorkspaceDerivedCache = WorkspaceDerivedCache(),
        keys: WorkspaceKeys = WorkspaceKeys(),
        apps: [SessionContext.App]? = nil,
        session: SessionExport? = nil,
        sessions: [SessionCopy] = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        self.capture = capture
        self.preview = preview
        self.live = live
        self.livePicture = livePicture
        self.notice = notice
        self.recordings = recordings
        self.details = details
        self.playback = playback
        self.primary = primary
        self.exporting = exporting
        self.update = update
        self.settings = settings
        self.layout = layout
        self.actions = actions
        self.apps = apps
        self.session = session
        self.sessions = sessions
        self.now = now
        self.calendar = calendar
        self.initial = initial
        self.keys = keys
        _selection = State(initialValue: initial.selectedSeveral.isEmpty ? WorkspaceSelection(initial.selected) : WorkspaceSelection(ids: initial.selectedSeveral))
        _query = State(initialValue: initial.query)
        _filters = State(initialValue: initial.filters)
        _showsPreferences = State(initialValue: initial.showsPreferences)
        _selectedSession = State(initialValue: initial.selectedSession)
        _cache = State(initialValue: cache)
        _unfolded = State(initialValue: initial.unfoldsEveryDay ? Set(recordings.compactMap { $0.created.map { calendar.startOfDay(for: $0) } }) : [])
        _widthStep = State(initialValue: WorkspaceLayout.step(for: initial.width ?? .infinity))
    }

    /// The columns drawn: the ones the person wants that this width has room for.
    var shown: WorkspaceLayout { layout.fitted(to: widthStep) }

    // MARK: Values (read by the body, the tests and the labels; none reads a live value)

    /// What one pass computes from the recordings: clips, then sections, the filter, what is
    /// visible, the selected clip and the summary. Made once per body pass and handed to
    /// everything that needs it, since each step sorts or asks for every clip's details.
    struct Derived {
        let sections: [ClipSection]
        let visible: [Clip]
        /// The one selected clip; nil with none and with several.
        let selected: Clip?
        /// Two or more selected clips; nil with none and with one.
        let several: SeveralClips?
        var hasSelection: Bool { selected != nil || several != nil }
        let summary: String?
        /// The visible clips' ids and each section's, made with the rest so a change handler
        /// does not map every clip again on every pass.
        let visibleIDs: [Recording.ID]
        let sectionIDs: [[Recording.ID]]
        /// The sessions to draw at the head of each day.
        var sessionRows: [Date: [SessionCopy]] = [:]
    }

    /// The input of the library pass: unchanged by a selection, a hover, Preferences, focus
    /// or the playing state, so those never run it again.
    func deriveKey(query: String, filters: ClipFilters, unfolded: Set<Date>) -> WorkspaceDerivedCache.Key {
        WorkspaceDerivedCache.key(
            recordings: recordings, details: details, exporting: exporting, sort: settings.sort, primary: primary,
            query: query, filters: filters, unfolded: unfolded, now: now, calendar: calendar, drawsLivePicture: livePicture != nil,
            sessions: sessions)
    }

    func derived() -> Derived { derived(query: query, unfolded: unfolded, selection: selection) }

    /// The same with the state handed in, so a test can change it without a window.
    func derived(query: String, unfolded: Set<Date>, selection: WorkspaceSelection, filters: ClipFilters? = nil) -> Derived {
        let filters = filters ?? self.filters
        let key = deriveKey(query: query, filters: filters, unfolded: unfolded)
        let value = cache.value(for: key) {
            let base = cache.base(for: key) {
                let clips = Clip.list(
                    recordings, sort: settings.sort, details: details, exporting: exporting, primary: primary, livePicture: livePicture)
                return WorkspaceDerivedCache.Base(sections: ClipSection.sections(clips, sort: settings.sort, now: now, calendar: calendar))
            }
            let sections = WorkspaceSearch.filter(
                base.sections, query: query, filters: filters, startOfToday: key.day, calendar: calendar, haystack: base.haystack)
            let visible = WorkspaceSearch.visible(sections, unfolded: unfolded)
            return WorkspaceDerivedCache.Value(
                sections: sections, visible: visible,
                summary: WorkspaceSearch.summary(visibleCount: visible.count, recordings: recordings, query: query, filters: filters),
                visibleIDs: visible.map(\.recording.id), sectionIDs: sections.map { $0.clips.map(\.recording.id) },
                sessionRows: SessionPlacement.rows(
                    sessions: sessions, sections: sections, recordings: recordings, sort: settings.sort,
                    filtering: !query.isEmpty || !filters.isEmpty, calendar: calendar))
        }
        let chosen = selection.clips(in: value.visible)
        return Derived(
            sections: value.sections, visible: value.visible, selected: chosen.count == 1 ? chosen[0] : nil,
            several: chosen.count > 1 ? SeveralClips(chosen) : nil,
            summary: value.summary, visibleIDs: value.visibleIDs, sectionIDs: value.sectionIDs,
            sessionRows: value.sessionRows)
    }


    /// Every clip, in `settings.sort` order.
    var clips: [Clip] {
        Clip.list(recordings, sort: settings.sort, details: details, exporting: exporting, primary: primary, livePicture: livePicture)
    }

    /// The clips under their day headings, less what the search leaves out.
    package var sections: [ClipSection] { derived().sections }

    /// The clips a person can see now: what `selection` is held to.
    var visible: [Clip] { derived().visible }

    package var stats: UsageStats { cache.stats(recordings: recordings, now: now, calendar: calendar) }

    /// The selected clip; nil when nothing is selected or it is no longer listed.
    package var selectedClip: Clip? { derived().selected }

    /// "9 clips · 1.05 GB", or "2 of 9 clips · 1.05 GB" during a search.
    package var summary: String? { derived().summary }

    var totalBytes: Int { recordings.reduce(0) { $0 + $1.bytes } }

    /// The overview's apps that have a chip: their rows are marked, and a click on one
    /// toggles its chip. Compared by value; the row never compares the closure.
    package var filteredApp: Set<String> { filters.apps }

    /// The apps the Filter menu offers: those the overview lists, longest in front first;
    /// until it has been read, the apps the clips used. Chips already on are always there.
    var appChoices: [String] {
        var names: [String]
        if let apps {
            names = apps.map(\.name)
        } else {
            names = Array(Set(recordings.flatMap { details($0).apps })).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
        let known = Set(names)
        names += filters.apps.filter { !known.contains($0) }.sorted()
        return names
    }

    /// The displays the Filter menu offers: the names among the listed clips, and any chip
    /// already on. The menu shows the section only for two or more.
    var displayChoices: [String] {
        let names = Set(recordings.compactMap { details($0).displayName }).union(filters.displays)
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Asks for the context of every clip, for a search to match. Never a picture.
    package func askForSearchContext() { askForSearchContext(for: recordings) }

    /// Asks for these recordings only: the whole library when a search begins, then just
    /// those that arrive while it is active.
    func askForSearchContext(for recordings: [Recording]) {
        guard WorkspaceSearch.needsContext(query, filters: filters) else { return }
        for recording in recordings where !recording.isInProgress { actions.wantContext(recording) }
    }

    /// Whether a change of query is the start of a search: the only time everything is asked.
    static func startsSearch(from old: String, to new: String) -> Bool {
        !WorkspaceSearch.isActive(old) && WorkspaceSearch.isActive(new)
    }

    /// Whose context a change asks for: every recording when a search or the first chip
    /// starts, none for a keystroke or another chip inside it, and only the new ones when
    /// the library changes during one.
    static func contextRequests(
        oldQuery: String, newQuery: String, oldFilters: ClipFilters = ClipFilters(), newFilters: ClipFilters = ClipFilters(),
        oldRecordings: [Recording], newRecordings: [Recording]
    ) -> [Recording] {
        guard WorkspaceSearch.needsContext(newQuery, filters: newFilters) else { return [] }
        if !WorkspaceSearch.needsContext(oldQuery, filters: oldFilters) { return newRecordings.filter { !$0.isInProgress } }
        let known = Set(oldRecordings.map(\.id))
        return newRecordings.filter { !known.contains($0.id) && !$0.isInProgress }
    }

    // MARK: Body

    package var body: some View {
        let derived = derived()
        let stats = stats
        let layout = shown
        // Every pass: a shortcut may run a button's action from an earlier pass (see
        // `WorkspaceKeys`), so the action only names its key and this pass answers it.
        keys.handle = { press($0) }
        return VStack(spacing: 0) {
            WorkspaceToolbar(
                query: $query, searchFocus: $searchFocused, keys: keys, layout: layout, settings: settings, summary: derived.summary,
                actions: actions)
            Rectangle().fill(Palette.line).frame(height: 1)
            HStack(spacing: 0) {
                // A column slides at its full width past the window's edge while the centre
                // takes or gives the room, both on `Motion.column`.
                if layout.showsSidebar {
                    HStack(spacing: 0) {
                        LiveWorkspaceSidebar(
                            state: capture, preview: preview, live: live, update: update, settings: settings, stats: stats,
                            apps: apps, calendar: calendar, totalBytes: totalBytes, showsPreferences: showsPreferences,
                            actions: actions, setShowsPreferences: { showsPreferences = $0 },
                            filteredApp: filteredApp, setFilter: { filters.toggle(app: $0) })
                            .frame(width: WorkspaceMetrics.sidebarWidth - 1)
                        Rectangle().fill(Palette.line).frame(width: 1)
                    }
                    .movesAsOnePiece()
                    .transition(.move(edge: .leading))
                }
                centre(derived, stats: stats)
                if layout.showsInspector {
                    HStack(spacing: 0) {
                    Rectangle().fill(Palette.line).frame(width: 1)
                    Group {
                        if let copy = shownSession {
                            SessionInspector(
                                copy: copy,
                                sources: SessionInspector.sources(
                                    of: copy, clips: derived.sections.flatMap(\.clips), now: now, calendar: calendar),
                                actions: actions)
                        } else if let several = derived.several {
                            SeveralClipsInspector(
                                several: several, speed: settings.playSpeed, session: session,
                                existing: several.existing(speed: settings.playSpeed, in: sessions), actions: actions, now: now, calendar: calendar)
                        } else {
                            ClipInspector(
                                clip: derived.selected, playback: derived.selected.map { playback($0.recording) } ?? .none,
                                speed: settings.playSpeed, actions: actions, now: now, calendar: calendar)
                        }
                    }
                    .frame(width: WorkspaceMetrics.inspectorWidth - 1)
                    }
                    .movesAsOnePiece()
                    .transition(.move(edge: .trailing))
                }
            }
            .animation(Motion.column(reduceMotion: reduceMotion, resizing: reach.isResizing), value: layout)
        }
        .frame(minWidth: Self.minimumWidth, minHeight: WorkspaceMetrics.minimumHeight)
        .onGeometryChange(for: CGFloat.self) { WorkspaceLayout.step(for: $0.size.width) } action: { widthStep = $0 }
        .background(WindowAnchor(reach: reach))
        .background(Palette.canvas)
        .environment(playing)
        .background(shortcuts)
        .onChange(of: derived.visibleIDs) { selection.clearIfMissing(from: derived.visible) }
        .onChange(of: query) { old, new in
            askForSearchContext(
                for: Self.contextRequests(oldQuery: old, newQuery: new, oldFilters: filters, newFilters: filters, oldRecordings: recordings, newRecordings: recordings))
        }
        .onChange(of: filters) { old, new in
            askForSearchContext(
                for: Self.contextRequests(oldQuery: query, newQuery: query, oldFilters: old, newFilters: new, oldRecordings: recordings, newRecordings: recordings))
        }
        .onChange(of: recordings.map(\.id)) { old, new in
            let known = Set(old)
            askForSearchContext(for: recordings.filter { !known.contains($0.id) })
        }
    }

    /// The centre column: the strip when the sidebar is hidden, the clips, the bar when the
    /// inspector is hidden and a clip is selected.
    private func centre(_ derived: Derived, stats: UsageStats) -> some View {
        let layout = shown
        return VStack(spacing: 0) {
            if layout.showsStrip {
                VStack(spacing: 0) {
                    WorkspaceStrip(
                        state: capture, stats: stats, apps: apps, calendar: calendar, settings: settings, actions: actions,
                        filteredApp: filteredApp, setFilter: { filters.toggle(app: $0) })
                        .frame(height: WorkspaceMetrics.stripHeight)
                    Rectangle().fill(Palette.line).frame(height: 1)
                }
                // A view that arrives is laid out where it will end, so a strip that only
                // faded stood at the window's left edge, over the sidebar still sliding out
                // (two Record buttons and two states in one place). It starts and ends a
                // sidebar's width to the right instead, which keeps it on the centre column's
                // moving edge.
                .movesAsOnePiece()
                .transition(.offset(x: WorkspaceMetrics.sidebarWidth).combined(with: .opacity))
            }
            WorkspaceClipsPane(
                notice: notice, sections: derived.sections, isLibraryEmpty: recordings.isEmpty, query: query,
                filters: filters, appChoices: appChoices, displayChoices: displayChoices, toggleApp: { filters.toggle(app: $0) },
                toggleState: { filters.toggle($0) }, toggleChip: { filters.toggle($0) }, removeChip: { filters.takeOff($0) },
                layout: settings.layout, selection: selection, hovered: initial.hovered, sectionIDs: derived.sectionIDs, unfolded: $unfolded, actions: actions,
                select: { recording in
                    selectedSession = nil
                    click(recording, visible: derived.visibleIDs)
                    actions.appear(recording)
                },
                clearSelection: { clearSelection() },
                clearQuery: { query = ""; filters = ClipFilters() },
                playback: playback, speed: settings.playSpeed, playing: playing, session: session,
                sessions: sessions, sessionRows: derived.sessionRows,
                selectedSession: shownSession?.id,
                selectSession: { copy in
                    selection.clear()
                    selectedSession = copy.id
                })
            if layout.showsSelectionBar(hasSelection: derived.hasSelection) {
                VStack(spacing: 0) {
                Rectangle().fill(Palette.line).frame(height: 1)
                Group {
                    if let several = derived.several {
                        SeveralClipsBar(
                            several: several, speed: settings.playSpeed, session: session,
                            existing: several.existing(speed: settings.playSpeed, in: sessions), actions: actions) { showInspector() }
                    } else if let clip = derived.selected {
                        SelectionBar(clip: clip, speed: settings.playSpeed, actions: actions) { showInspector() }
                    }
                }
                .frame(height: WorkspaceMetrics.selectionBarHeight)
                }
                .movesAsOnePiece()
                .transition(.move(edge: .bottom))
            }
        }
        .frame(minWidth: WorkspaceMetrics.centreMinimumWidth, maxWidth: .infinity)
    }

    /// A click on a clip, by the keys held with it: ⌘ adds or removes the clip, ⇧ selects
    /// the range from the last clicked clip in the order shown, neither selects it alone.
    /// The second click of a ⌘-double-click changes nothing: the first already chose.
    private func click(_ recording: Recording, visible: [Recording.ID]) {
        let event = NSApp.currentEvent
        let flags = event?.modifierFlags ?? []
        let kind = WorkspaceSelection.Click.kind(command: flags.contains(.command), shift: flags.contains(.shift))
        let isRepeat = (event?.type == .leftMouseUp || event?.type == .leftMouseDown) && (event?.clickCount ?? 1) > 1
        if kind == .toggle, isRepeat { return }
        selection.click(recording, kind, in: visible)
    }

    /// The selected made video, while it is still among the files found.
    var shownSession: SessionCopy? {
        guard let selectedSession else { return nil }
        return sessions.first { $0.id == selectedSession }
    }

    private func clearSelection() {
        selection.clear()
        selectedSession = nil
    }

    /// The narrowest the window can be, whatever the person wants shown: the centre column
    /// alone. Wanted panels give way on the way down (`WorkspaceLayout.fitted`).
    static let minimumWidth = WorkspaceMetrics.centreMinimumWidth

    /// The person opens the sidebar: it is wanted from now on, and a window with no room
    /// for it grows until it has, as a Finder window does.
    private func showSidebar() {
        actions.setShowsSidebar(true)
        reach.widen(to: WorkspaceLayout.widthToShowSidebar)
    }

    private func showInspector() {
        actions.setShowsInspector(true)
        reach.widen(to: layout.widthToShowInspector)
    }

    /// The keys the window answers, each bound once, here: the app has no menu bar, and the
    /// sidebar, the strip and Preferences (in this window) bind none of their own.
    enum Shortcut: CaseIterable {
        case record, preferences, escape, quit

        var keys: String {
            switch self {
            case .record: "⌘R"
            case .preferences: "⌘,"
            case .escape: "Esc"
            case .quit: "⌘Q"
            }
        }

        var title: String {
            switch self {
            case .record: "Record or stop"
            case .preferences: "Preferences"
            case .escape: "Escape"
            case .quit: "Quit"
            }
        }
    }

    /// What Escape does: Preferences open closes them; else a focused filter field handles it
    /// (clears the words, then the chips, then lets go); else chips clear; else the selection clears.
    enum EscapeAction: Equatable {
        case closePreferences, filterField, clearFilters, clearSelection

        static func choose(showsPreferences: Bool, searchFocused: Bool, hasChips: Bool = false) -> EscapeAction {
            if showsPreferences { return .closePreferences }
            if searchFocused { return .filterField }
            return hasChips ? .clearFilters : .clearSelection
        }
    }

    /// What a key does with this pass's values. Only `keys.handle` calls it.
    private func press(_ key: WorkspaceKeys.Key) {
        switch key {
        // By what is drawn, not what is wanted: a panel the width has hidden is opened.
        case .sidebar: if shown.showsSidebar { actions.setShowsSidebar(false) } else { showSidebar() }
        case .inspector: if shown.showsInspector { actions.setShowsInspector(false) } else { showInspector() }
        case .filter: searchFocused = true
        case .record: if capture.canToggle { actions.toggleRecording() }
        case .preferences:
            if shown.showsSidebar {
                showsPreferences.toggle()
            } else {
                // Preferences live in the sidebar: show it, open on them.
                showSidebar()
                showsPreferences = true
            }
        case .escape:
            switch EscapeAction.choose(showsPreferences: showsPreferences, searchFocused: searchFocused, hasChips: !filters.isEmpty) {
            case .closePreferences: showsPreferences = false
            case .filterField:
                // The words first, then the chips, then the field lets go.
                if !query.isEmpty { query = "" } else if !filters.isEmpty { filters = ClipFilters() } else { searchFocused = false }
            case .clearFilters: filters = ClipFilters()
            case .clearSelection: clearSelection()
            }
        case .quit: actions.quit()
        }
    }

    @ViewBuilder
    private func hiddenButton(_ shortcut: Shortcut) -> some View {
        switch shortcut {
        case .record:
            Button(shortcut.title) { keys.press(.record) }
                .keyboardShortcut("r", modifiers: .command)
        case .preferences:
            Button(shortcut.title) { keys.press(.preferences) }
                .keyboardShortcut(",", modifiers: .command)
        case .escape:
            // Not a button: read where key presses enter the app (see `EscapeKey`).
            EscapeKey { keys.press(.escape) }
        case .quit:
            Button(shortcut.title) { keys.press(.quit) }
                .keyboardShortcut("q", modifiers: .command)
        }
    }

    private var shortcuts: some View {
        ZStack {
            ForEach(Shortcut.allCases, id: \.self) { hiddenButton($0) }
        }
        .opacity(0)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// The shortcuts bound in this scene, one line each: a key twice here would be a bug.
    static func shortcutLabels(canToggle: Bool) -> [String] {
        Shortcut.allCases.map { "shortcut: \($0.keys) \($0.title)\($0 == .record && !canToggle ? " (dimmed)" : "")" }
    }

    // MARK: Words

    /// Everything a person would read in the window, for a tool that checks it without a screen.
    package var labels: [String] {
        let derived = derived()
        return Self.labels(
            capture: capture, preview: preview != nil, notice: notice, recordings: recordings, sections: derived.sections,
            selected: derived.selected, several: derived.several, playback: derived.selected.map { playback($0.recording) } ?? .none, update: update,
            settings: settings, layout: shown, query: query, filters: filters, appChoices: appChoices, displayChoices: displayChoices,
            showsPreferences: showsPreferences, stats: stats,
            apps: apps, calendar: calendar, summary: derived.summary, now: now, session: session,
            sessions: sessions, sessionRows: derived.sessionRows, selectedSession: shownSession)
    }

    /// The same from plain values, so a tool can list the words of any state.
    package static func labels(
        capture: CaptureState, preview: Bool, notice: RecorderModel.Notice?, recordings: [Recording],
        sections: [ClipSection], selected: Clip?, several: SeveralClips? = nil, playback: ClipPlayback, update: UpdateState?, settings: MenuSettings,
        layout: WorkspaceLayout, query: String, filters: ClipFilters = ClipFilters(), appChoices: [String] = [],
        displayChoices: [String] = [], showsPreferences: Bool, stats: UsageStats, apps: [SessionContext.App]?,
        calendar: Calendar, summary: String?, now: Date = Date(), session: SessionExport? = nil,
        sessions: [SessionCopy] = [], sessionRows: [Date: [SessionCopy]] = [:], selectedSession: SessionCopy? = nil
    ) -> [String] {
        var lines = ["== toolbar"]
        lines += WorkspaceToolbar.labels(query: query, layout: layout, settings: settings, summary: summary)
        if layout.showsSidebar {
            lines.append("== sidebar")
            lines += WorkspaceSidebar.labels(
                state: capture, update: update, settings: settings, stats: stats, apps: apps, calendar: calendar,
                totalBytes: recordings.reduce(0) { $0 + $1.bytes }, preview: preview, showsPreferences: showsPreferences,
                filteredApp: filters.apps)
        } else {
            lines.append("== strip")
            lines += WorkspaceStrip.labels(state: capture, stats: stats, settings: settings)
        }
        lines.append("== clips")
        lines += WorkspaceClipsPane.labels(
            sections: sections, isLibraryEmpty: recordings.isEmpty, query: query, filters: filters, appChoices: appChoices,
            displayChoices: displayChoices, layout: settings.layout, notice: notice,
            selected: Set((several?.clips ?? [selected].compactMap { $0 }).map(\.recording.id)), speed: settings.playSpeed, session: session,
            sessions: sessions, sessionRows: sessionRows, selectedSession: selectedSession?.id)
        if layout.showsInspector {
            lines.append("== inspector")
            if let selectedSession {
                lines += SessionInspector.labels(
                    selectedSession,
                    sources: SessionInspector.sources(of: selectedSession, clips: sections.flatMap(\.clips), now: now, calendar: calendar))
            } else if let several {
                lines += SeveralClipsInspector.labels(
                    several: several, speed: settings.playSpeed, session: session, existing: several.existing(speed: settings.playSpeed, in: sessions),
                    now: now, calendar: calendar)
            } else {
                lines += ClipInspector.labels(clip: selected, playback: playback, speed: settings.playSpeed, now: now, calendar: calendar)
            }
        } else if let several {
            lines.append("== selection bar")
            lines += SeveralClipsBar.labels(
                several: several, speed: settings.playSpeed, session: session, existing: several.existing(speed: settings.playSpeed, in: sessions))
        } else if let selected {
            lines.append("== selection bar")
            lines += SelectionBar.labels(clip: selected, speed: settings.playSpeed)
        }
        lines.append("== shortcuts")
        lines += shortcutLabels(canToggle: capture.canToggle)
        return lines
    }
}

private extension View {
    /// For a part that slides in or out whole: its insides are placed inside it, once, and
    /// only the whole moves. Without this each view inside took part in the move by itself,
    /// and the ones that settle their layout as the column arrives (a button that picks its
    /// title to fit, the live pane) stood apart from the rest on the way. Taking the
    /// animation away from the insides instead (`transaction`) also took it from the slide.
    func movesAsOnePiece() -> some View {
        geometryGroup()
    }
}
