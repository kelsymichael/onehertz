import AppKit
import OneHertzCore
import SwiftUI

/// The centre column: a notice when there is one, the "CLIPS" header, then the clips under
/// their day headings, as a grid or a list. A click selects, a ⌘-click or ⇧-click selects
/// several, a double-click plays, a click on the empty space clears the selection. Brief clips fold into one row a day, except while
/// searching (the sections handed in already reflect that).
struct WorkspaceClipsPane: View {
    let notice: RecorderModel.Notice?
    /// Already filtered by the search.
    let sections: [ClipSection]
    /// True when there is nothing to list at all, as against nothing that matches.
    let isLibraryEmpty: Bool
    /// The Favorites scope is chosen: the header says so, and an empty list may mean "no favorite yet".
    var favoritesOnly = false
    var hasFavorites = true
    /// A project's scope is chosen: its name heads the list, and `projectIsEmpty` says it holds no clip.
    var projectName: String?
    var projectIsEmpty = false
    let query: String
    /// The chips on, and the apps the Filter menu offers.
    var filters = ClipFilters()
    var appChoices: [String] = []
    /// The display names among the clips: the menu's Display section needs two or more.
    var displayChoices: [String] = []
    var toggleApp: (String) -> Void = { _ in }
    var toggleState: (ClipFilters.State) -> Void = { _ in }
    var toggleChip: (ClipFilters.Chip) -> Void = { _ in }
    var removeChip: (ClipFilters.Chip) -> Void = { _ in }
    let layout: ClipLayout
    /// The order of the clips and what a click on a table heading asks for (the list layout).
    var sort: ClipSort = .newest
    var setSort: (ClipSort) -> Void = { _ in }
    let selection: WorkspaceSelection
    /// A clip drawn hovered whatever the pointer does: for a tool that draws one state. The
    /// pointer itself is a card's own `@State`, so a hover never redraws the panel.
    let hovered: Recording.ID?
    /// Each section's clip ids, as handed in with the sections (made once with them).
    let sectionIDs: [[Recording.ID]]
    /// The days whose short clips are opened out.
    @Binding var unfolded: Set<Date>
    /// The days the person opened or closed (`DayRows.isOpen` decides the rest).
    @Binding var dayChoices: [Date: Bool]
    /// The clip under the pointer, shared by a day's track and its cards.
    var link: HoverLink?
    var now = Date()
    var calendar = Calendar.current
    let actions: MenuActions
    let select: (Recording) -> Void
    let clearSelection: () -> Void
    /// Empties the search and the chips, for the no-match state.
    var clearQuery: () -> Void = {}
    /// The share copy the model would play for a recording (the inspector's answer).
    var playback: (Recording) -> ClipPlayback = { _ in .none }
    /// The share speed a card's button makes when there is no copy yet.
    var speed: ShareExporter.Speed = .x60
    /// Who is playing in the window: one movie at a time, shared with the inspector.
    var playing: PlaybackFocus?
    /// The one video being made of several clips, if any.
    var session: SessionExport?
    /// The made one-video files, to tell a heading's button to open one; and the ones to draw under each day.
    var sessions: [SessionCopy] = []
    var sessionRows: [Date: [SessionCopy]] = [:]
    /// The made video the inspector shows, by its id, and what a click on a row does.
    var selectedSession: SessionCopy.ID?
    var selectSession: (SessionCopy) -> Void = { _ in }
    /// The View menu's three settings (kept by the model; the pane only shows and sets them).
    var foldsShort = true
    var collapsesEarlier = false
    var showsTimeline = true
    /// The videos menu's "Show in Made Videos": the panel switches the sidebar's scope.
    var showMadeVideos: () -> Void = {}

    static let noMatchTitle = "No clips match"
    static let noMatchText = "Nothing here has all of those words. Clear the search field to see every clip."
    static let clearFilterTitle = "Clear Filter"
    static let heading = "Clips"
    static let favoritesHeading = "Favorites"
    static let noFavoritesTitle = "No favorites yet"
    static let noFavoritesText = "Select a clip and choose Mark as Favorite in the inspector, or right-click it."
    /// Whether the empty state is "no favorite at all" rather than "nothing matches".
    static func hasNoFavorites(favoritesOnly: Bool, hasFavorites: Bool) -> Bool { favoritesOnly && !hasFavorites }
    static let filterTitle = "Filter"
    static let viewTitle = "View"
    static let noDaysTitle = "Days show when sorted by date"
    static let sortByDateTitle = "Sort by Newest First"
    /// Days, their tracks and the short-clip fold exist only in a date sort.
    static func hasDays(_ sort: ClipSort) -> Bool { sort == .newest || sort == .oldest }
    static let foldTitle = "Fold Clips Under a Minute"
    static let collapseTitle = "Collapse Earlier Days"
    static let timelineTitle = "Timeline"
    static let clearAllTitle = "Clear All"
    static let appsTitle = "Apps"
    static let dayTitle = "Day"
    static let lengthTitle = "Length"
    static let displayTitle = "Display"
    static let otherTitle = "Other"
    /// The Display section is worth showing only when there is a choice.
    static func showsDisplays(_ names: [String]) -> Bool { names.count >= 2 }
    static let chipRowHeight: CGFloat = 32
    static func removeLabel(_ chip: ClipFilters.Chip) -> String { "Remove filter \(chip.title)" }
    static let noMatchChipsText = "Nothing here matches the search and the filters together. Clear the filters to see more clips."
    static let headerHeight: CGFloat = 35
    static let sidePadding: CGFloat = 16
    /// Between one day's surface and the next.
    static let dayGap: CGFloat = 10

    var body: some View {
        VStack(spacing: 0) {
            if let notice {
                NoticeCard(notice: notice, actions: actions)
                    .padding(.horizontal, Self.sidePadding)
                    .padding(.vertical, 10)
            }
            header
            if !filters.isEmpty { chipRow }
            Rectangle().fill(Palette.line).frame(height: 1)
            if sections.isEmpty {
                empty
            } else if layout == .list {
                WorkspaceClipTable(
                    clips: sections.flatMap(\.clips), sort: sort, setSort: setSort, selection: selection, hovered: hovered,
                    now: now, calendar: calendar, actions: actions, select: select, clearSelection: clearSelection)
            } else {
                GeometryReader { proxy in
                    ScrollView {
                        content
                            .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
                            // Behind the clips, not around them: a click that lands on a clip never reaches it.
                            .background(Color.clear.contentShape(Rectangle()).onTapGesture { clearSelection() })
                    }
                }
            }
        }
        .background(Palette.canvas)
        // A filter, a sort or a layout change: no card keeps playing.
        .onChange(of: sectionIDs) { playing?.stopCards() }
        .onChange(of: layout) { playing?.stopCards() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(projectName ?? (favoritesOnly ? Self.favoritesHeading : Self.heading))
                .textCase(.uppercase)
                .font(.paneFont(11.5, .semibold))
                .tracking(0.575)
                .foregroundStyle(.secondary)
            if let summary = WorkspaceClipText.summary(sections) {
                Text(summary)
                    .font(.paneFont(11.5).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            // The list is a flat table with no days: nothing here applies to it.
            if layout == .grid { viewMenu }
            filterMenu
        }
        .padding(.horizontal, Self.sidePadding)
        .frame(height: Self.headerHeight)
    }

    private var isFiltering: Bool { !query.isEmpty || !filters.isEmpty }

    /// The days the View menu shows: the same rule `DayRows` gives the pane's body and its labels.
    private func dayIsOpen(_ section: ClipSection, index: Int) -> Bool {
        section.day.map {
            DayRows.isOpen($0, index: index, choices: dayChoices, filtering: isFiltering, collapsesEarlier: collapsesEarlier)
        } ?? true
    }

    private func isSelected(_ id: Recording.ID) -> Bool { selection.ids.contains(id) }

    /// A clip picked on a day's track or in its row. A folded clip can only be selected
    /// where it is listed, so its day's short clips come out first.
    private func pick(_ id: Recording.ID, in section: ClipSection) {
        guard let clip = section.clips.first(where: { $0.recording.id == id }) else { return }
        if let day = section.day, section.folded.contains(id) { unfolded.insert(day) }
        select(clip.recording)
    }

    /// A closed day: its heading and its row on one surface.
    @ViewBuilder
    private func closedDay(_ section: ClipSection, day: Date, heading: some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            heading
            DayRow(
                section: section, summary: DaySummary.make(section),
                timeline: DayTimeline.make(section.clips, day: day, now: now, calendar: calendar), day: day, calendar: calendar,
                isSelected: isSelected, link: link, actions: actions, select: { pick($0.id, in: section) }, open: { dayChoices[day] = true },
                showsTrack: layout == .grid)
                .padding(.bottom, DaySurface.padding)
        }
        .daySurface(.whole)
        .padding(.top, Self.dayGap)
    }

    /// An open day, as rows of the lazy stack that draw one surface between them: the
    /// heading, the track, the cards, the short clips' line and the foot.
    @ViewBuilder
    private func openDay(_ section: ClipSection, day: Date, isUnfolded: Bool, heading: some View) -> some View {
        heading
            .daySurface(.top)
            .padding(.top, Self.dayGap)
        // The track belongs with the cards: a list is a table, and reads top to bottom by time already.
        if layout == .grid, showsTimeline {
            DayTimelineBand(
                timeline: DayTimeline.make(section.clips, day: day, now: now, calendar: calendar), day: day, calendar: calendar,
                isSelected: isSelected, link: link,
                select: { pick($0, in: section) })
                .padding(.horizontal, 2)
                .padding(.bottom, WorkspaceMetrics.cardGap)
                .daySurface(.middle)
                // Blocks get their colour from each clip's context, folded clips too.
                .onAppear { for clip in section.clips where !clip.recording.isInProgress { actions.wantContext(clip.recording) } }
        }
        cards(section.shown(unfolded: isUnfolded))
            .daySurface(.middle)
        // Short clips: a quiet line after the cards, never a bar at the head.
        if !section.folded.isEmpty {
            shortClips(section, isUnfolded: isUnfolded)
                .padding(.horizontal, 2)
                .padding(.top, 10)
                .daySurface(.middle)
        }
        Color.clear.frame(height: DaySurface.padding)
            .daySurface(.bottom)
    }

    private func cards(_ clips: [Clip]) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: WorkspaceMetrics.cardMinimumWidth), spacing: WorkspaceMetrics.cardGap, alignment: .top)],
            alignment: .leading, spacing: WorkspaceMetrics.cardGap
        ) {
            ForEach(clips, id: \.recording.id) { clip in
                WorkspaceClipCard(
                    clip: clip, isSelected: selection.isSelected(clip.recording), isHovered: hovered == clip.recording.id,
                    actions: actions, select: { select(clip.recording) },
                    playback: playback(clip.recording), speed: speed, focus: playing,
                    make: { actions.make(clip.recording, .share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight)) },
                    link: link)
            }
        }
    }

    private func shortClips(_ section: ClipSection, isUnfolded: Bool) -> some View {
        ShortClipsLine(section: section, isUnfolded: isUnfolded) {
            guard let day = section.day else { return }
            unfolded = isUnfolded ? unfolded.subtracting([day]) : unfolded.union([day])
        }
    }

    private func dayToggle(_ section: ClipSection, day: Date, isOpen: Bool) -> some View {
        Button { dayChoices[day] = !isOpen } label: {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                DisclosureChevron(isOpen: isOpen).foregroundStyle(.secondary)
                SectionHeading(section: section)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(DayRows.toggleLabel(section.title ?? "", isOpen: isOpen))
        .help(isOpen ? "Fold this day into one row" : "Show this day's clips")
    }

    /// How days and short clips are drawn, in one menu before Filter, ticked when on. Its
    /// settings are kept between launches. Changing "Collapse Earlier Days" lets go of the days the person opened or closed.
    private var viewMenu: some View {
        Menu {
            // All three are about days, and a list sorted by length or size has none: say so and
            // offer the way back, rather than three ticks that change nothing.
            if !Self.hasDays(sort) {
                Section(Self.noDaysTitle) {
                    Button(Self.sortByDateTitle) { setSort(.newest) }
                }
            }
            Group {
                Toggle(Self.foldTitle, isOn: Binding(get: { foldsShort }, set: { actions.setFoldsShortClips($0) }))
                Toggle(Self.collapseTitle, isOn: Binding(
                    get: { collapsesEarlier },
                    set: { DayRows.applyCollapse($0, choices: &dayChoices, set: actions.setCollapsesEarlierDays) }))
                Toggle(Self.timelineTitle, isOn: Binding(get: { showsTimeline }, set: { actions.setShowsDayTimeline($0) }))
            }
            .disabled(!Self.hasDays(sort))
        } label: {
            MenuFace(kind: .bare, padding: 6) { ControlLabel(Self.viewTitle, symbol: "eye") }
        }
        .controlMenu()
        .fixedSize()
        .help("How days and short clips are shown")
    }

    /// Adds a chip: reachable with none on. Apps, day, length, display (only with two or more), then the states and agent input, ticked when on.
    private var filterMenu: some View {
        Menu {
            Section(Self.appsTitle) {
                if appChoices.isEmpty {
                    Text(OverviewStrip.noApps)
                } else {
                    ForEach(appChoices, id: \.self) { name in
                        Toggle(name, isOn: Binding(get: { filters.apps.contains(name) }, set: { _ in toggleApp(name) }))
                    }
                }
            }
            Section(Self.dayTitle) {
                ForEach(ClipFilters.Day.allCases, id: \.self) { day in
                    Toggle(day.title, isOn: Binding(get: { filters.days.contains(day) }, set: { _ in toggleChip(.day(day)) }))
                }
            }
            Section(Self.lengthTitle) {
                ForEach(ClipFilters.Length.allCases, id: \.self) { length in
                    Toggle(length.title, isOn: Binding(get: { filters.lengths.contains(length) }, set: { _ in toggleChip(.length(length)) }))
                }
            }
            if Self.showsDisplays(displayChoices) {
                Section(Self.displayTitle) {
                    ForEach(displayChoices, id: \.self) { name in
                        Toggle(name, isOn: Binding(get: { filters.displays.contains(name) }, set: { _ in toggleChip(.display(name)) }))
                    }
                }
            }
            Section(Self.otherTitle) {
                ForEach(ClipFilters.State.allCases, id: \.self) { state in
                    Toggle(state.title, isOn: Binding(get: { filters.states.contains(state) }, set: { _ in toggleState(state) }))
                }
                Toggle(ClipFilters.Chip.agentTitle, isOn: Binding(get: { filters.agentInput }, set: { _ in toggleChip(.agentInput) }))
            }
        } label: {
            MenuFace(kind: .bare, padding: 6) { ControlLabel(Self.filterTitle, symbol: "line.3.horizontal.decrease") }
        }
        .controlMenu()
        .fixedSize()
        .help("Show only some clips: by app, day, length, display, with a copy, not closed or with agent input")
    }

    /// One capsule per chip, each with a button that takes it off, then Clear All for two
    /// or more. It scrolls sideways rather than squeezing at the narrowest column.
    private var chipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(filters.chips, id: \.self) { chip in
                    Button { removeChip(chip) } label: {
                        HStack(spacing: 4) {
                            Text(chip.title).lineLimit(1)
                            Image(systemName: "xmark").font(.paneFont(8.5, .bold)).accessibilityHidden(true)
                        }
                        .font(.paneFont(11, .medium))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Palette.selectionFill))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Self.removeLabel(chip))
                    .help(Self.removeLabel(chip))
                }
                if filters.chips.count > 1 {
                    Button(Self.clearAllTitle) { filters.chips.forEach(removeChip) }
                        .buttonStyle(.plain)
                        .font(.paneFont(11))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 4)
                }
            }
            .padding(.horizontal, Self.sidePadding)
        }
        .frame(height: Self.chipRowHeight)
    }

    private var content: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                let isUnfolded = section.day.map(unfolded.contains) ?? false
                let isOpen = dayIsOpen(section, index: index)
                let heading = HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let day = section.day {
                        dayToggle(section, day: day, isOpen: isOpen)
                        if !isOpen {
                            ForEach(DaySummary.make(section).warnings, id: \.self) { warning in
                                Text(warning).font(.paneFont(10.5, .medium)).foregroundStyle(Palette.warningText).lineLimit(1)
                            }
                        }
                    } else {
                        SectionHeading(section: section)
                    }
                    Spacer(minLength: 0)
                    // A day's clips as one video: all the clips under the heading, folded ones too.
                    let together = section.day == nil ? [] : SessionText.recordings(section.clips)
                    // The videos made of this day sit on the heading as a menu.
                    let made = section.day.flatMap { sessionRows[$0] } ?? []
                    DayHeadingTools(
                        together: together, copies: made, speed: speed, session: session,
                        existing: SessionMatch.existing(for: together, speed: speed, in: sessions),
                        make: actions.makeSession, play: actions.openSession, showMade: showMadeVideos)
                }
                if let day = section.day {
                    // The heading sits at the head of the day's surface, the same place open or closed.
                    let inside = heading.padding(.top, 8).padding(.bottom, 6)
                    if isOpen {
                        openDay(section, day: day, isUnfolded: isUnfolded, heading: inside)
                    } else {
                        closedDay(section, day: day, heading: inside)
                    }
                } else {
                    // No days (a flat sort): the clips lie on the canvas.
                    heading
                        .padding(.horizontal, Self.sidePadding - 2)
                        .padding(.top, section.title == nil ? 0 : 6)
                        .padding(.bottom, section.title == nil ? 0 : 4)
                    cards(section.shown(unfolded: isUnfolded))
                        .padding(.horizontal, Self.sidePadding)
                    if !section.folded.isEmpty {
                        shortClips(section, isUnfolded: isUnfolded)
                            .padding(.horizontal, Self.sidePadding + 2)
                            .padding(.top, 10)
                    }
                }
            }
            Color.clear.frame(height: 16)
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var empty: some View {
        if projectName != nil, projectIsEmpty {
            VStack(spacing: 6) {
                Image(systemName: "circle.dashed").font(.title).foregroundStyle(.tertiary)
                Text(ProjectText.emptyTitle).font(.headline)
                Text(ProjectText.emptyText).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .combine)
        } else if Self.hasNoFavorites(favoritesOnly: favoritesOnly, hasFavorites: hasFavorites) {
            VStack(spacing: 6) {
                Image(systemName: "star").font(.title).foregroundStyle(.tertiary)
                Text(Self.noFavoritesTitle).font(.headline)
                Text(Self.noFavoritesText).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .combine)
        } else {
        VStack(spacing: 6) {
            Image(systemName: isLibraryEmpty ? "film.stack" : "magnifyingglass")
                .font(.title)
                .foregroundStyle(.tertiary)
            Text(isLibraryEmpty ? ClipsPane.emptyTitle : Self.noMatchTitle).font(.headline)
            Text(isLibraryEmpty ? ClipsPane.emptyText : (filters.isEmpty ? Self.noMatchText : Self.noMatchChipsText))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if !isLibraryEmpty {
                Button(Self.clearFilterTitle, action: clearQuery)
                    .buttonStyle(.control())
                    .padding(.top, 6)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        }
    }

    static func labels(
        sections: [ClipSection], isLibraryEmpty: Bool, favoritesOnly: Bool = false, hasFavorites: Bool = true, projectName: String? = nil, projectIsEmpty: Bool = false,
        projects: [ProjectList.Project] = [], query: String, filters: ClipFilters = ClipFilters(), appChoices: [String] = [], displayChoices: [String] = [],
        layout: ClipLayout, notice: RecorderModel.Notice?,
        selected: Set<Recording.ID> = [], speed: ShareExporter.Speed = .x60, session: SessionExport? = nil,
        sessions: [SessionCopy] = [], sessionRows: [Date: [SessionCopy]] = [:], selectedSession: SessionCopy.ID? = nil,
        dayChoices: [Date: Bool] = [:], now: Date = Date(), calendar: Calendar = .current,
        foldsShort: Bool = true, collapsesEarlier: Bool = false, showsTimeline: Bool = true, unfolded: Set<Date> = [],
        sort: ClipSort = .newest, tableWidth: CGFloat = 1000
    ) -> [String] {
        var lines: [String] = []
        if let notice { lines.append("notice: \(notice.text)") }
        lines.append("header: \((projectName ?? (favoritesOnly ? favoritesHeading : heading)).uppercased())\(WorkspaceClipText.summary(sections).map { " · \($0)" } ?? "")")
        if !isLibraryEmpty {
            let apps = appChoices.isEmpty ? OverviewStrip.noApps : appChoices.map { "\($0)\(filters.apps.contains($0) ? " [on]" : "")" }.joined(separator: ", ")
            let states = ClipFilters.State.allCases.map { "\($0.title)\(filters.states.contains($0) ? " [on]" : "")" }.joined(separator: ", ")
            func tick(_ title: String, _ on: Bool) -> String { "\(title)\(on ? " [on]" : "")" }
            let days = ClipFilters.Day.allCases.map { tick($0.title, filters.days.contains($0)) }.joined(separator: ", ")
            let lengths = ClipFilters.Length.allCases.map { tick($0.title, filters.lengths.contains($0)) }.joined(separator: ", ")
            let displays = showsDisplays(displayChoices)
                ? "; \(displayTitle): " + displayChoices.map { tick($0, filters.displays.contains($0)) }.joined(separator: ", ") : ""
            if layout == .grid {
                let off = hasDays(sort) ? "" : "; all disabled: \(noDaysTitle); button: \(sortByDateTitle)"
                lines.append("menu: \(viewTitle) (\(tick(foldTitle, foldsShort)), \(tick(collapseTitle, collapsesEarlier)), \(tick(timelineTitle, showsTimeline))\(off))")
            }
            lines.append("menu: \(filterTitle) (\(appsTitle): \(apps); \(dayTitle): \(days); \(lengthTitle): \(lengths)\(displays); \(states), \(tick(ClipFilters.Chip.agentTitle, filters.agentInput)))")
            if !filters.isEmpty {
                lines.append("chips: " + filters.chips.map { "\($0.title) ×" }.joined(separator: ", "))
                lines += filters.chips.map { "  button: \($0.title) × (\(removeLabel($0)))" }
                if filters.chips.count > 1 { lines.append("  button: \(clearAllTitle)") }
            }
        }
        if sections.isEmpty, projectName != nil, projectIsEmpty {
            return lines + ["empty: \(ProjectText.emptyTitle) / \(ProjectText.emptyText)"]
        }
        if sections.isEmpty, hasNoFavorites(favoritesOnly: favoritesOnly, hasFavorites: hasFavorites) {
            return lines + ["empty: \(noFavoritesTitle) / \(noFavoritesText)"]
        }
        if sections.isEmpty {
            let words = query.isEmpty ? "" : " for \"\(query)\""
            return lines + (isLibraryEmpty ? ClipsPane.emptyLabels : ["empty: \(noMatchTitle)\(words) / \(filters.isEmpty ? noMatchText : noMatchChipsText) / button: \(clearFilterTitle)"])
        }
        if layout == .list {
            lines.append("layout: list")
            return lines + ClipTable.labels(
                clips: sections.flatMap(\.clips), sort: sort, selected: selected, width: tableWidth, now: now, calendar: calendar,
                projects: projects)
        }
        lines.append("layout: \(layout.rawValue); click selects, ⌘-click adds or removes, ⇧-click selects a range, double-click plays, click on empty space clears; hover or selected: round play button (grid)")
        let filtering = !query.isEmpty || !filters.isEmpty
        for (index, section) in sections.enumerated() {
            let isOpen = section.day.map {
                DayRows.isOpen($0, index: index, choices: dayChoices, filtering: filtering, collapsesEarlier: collapsesEarlier)
            } ?? true
            if let title = section.title { lines.append("day: \(title) · \(section.total ?? "")\(section.day == nil ? "" : isOpen ? " [open]" : " [closed]")") }
            let together = section.day == nil ? [] : SessionText.recordings(section.clips)
            if layout == .grid, let day = section.day, let made = sessionRows[day], !made.isEmpty {
                lines.append("  " + VideosMenu.labelLine(made))
            }
            if !together.isEmpty {
                if let session, session.recordings == Set(together.map(\.id)) {
                    lines.append("  \(SessionText.progress(session.fraction))")
                } else {
                    let existing = SessionMatch.existing(for: together, speed: speed, in: sessions)
                    lines.append("  " + SessionButton.labelLine(recordings: together, speed: speed, session: session, existing: existing))
                }
            }
            if let day = section.day, !isOpen {
                lines += DaySummary.make(section).labels
                if layout == .grid { lines.append("  \(DayRow.rhythmTitle): " + DayTimeline.make(section.clips, day: day, now: now, calendar: calendar).blocks.map { "\(Int(($0.start * 100).rounded()))%" }.joined(separator: " ")) }
                continue
            }
            if let day = section.day, layout == .grid, showsTimeline {
                lines += DayTimeline.make(section.clips, day: day, now: now, calendar: calendar).labels(day: day, calendar: calendar).map { "  " + $0 }
            }
            let isUnfolded = section.day.map(unfolded.contains) ?? false
            for clip in section.shown(unfolded: isUnfolded) {
                let isSelected = selected.contains(clip.recording.id)
                lines.append("clip: \(clip.headline)\(clip.isFavorite ? " [favorite]" : "")\(ProjectText.markLabel(clip, in: projects).map { " " + $0 } ?? "")\(isSelected ? " [selected]" : "")")
                if layout == .grid {
                    lines.append("  \(clip.recordedLength.map { "\($0)\(clip.playLength(at: speed).map { " → plays \($0) at \(speed.rawValue)×" } ?? "") · " } ?? "")\(WorkspaceClipText.infoLabel(clip))")
                } else {
                    lines.append("  \(clip.recordedLength.map { "\($0) · " } ?? "")\(clip.detail(grouped: true)) · \(clip.size)\(clip.tags.isEmpty ? "" : " " + clip.tags.map { "[\($0.text)]" }.joined(separator: " "))")
                }
                if layout == .grid, let line = CardPlayMode.mode(for: clip, speed: speed).label(speed: speed) { lines.append("  \(line)") }
                if let export = clip.export { lines.append("  making a copy: \(Int((export.fraction * 100).rounded()))%") }
                if clip.recording.isInProgress { lines.append("  picture: live preview") }
                lines.append("  help: \(clip.lengthHelp)")
                lines.append("  \(WorkspaceClipText.menuLabel(clip, projects: projects))")
            }
            if !section.folded.isEmpty, layout == .grid {
                lines.append("short clips: \(section.shortLine(unfolded: isUnfolded)) (help: \(isUnfolded ? ClipSection.hideHelp : ClipSection.showHelp); VoiceOver: \(section.shortLineAccessibility(unfolded: isUnfolded)))")
            } else if !section.folded.isEmpty {
                let names = section.clips.filter { section.folded.contains($0.recording.id) }.map { "\($0.headline) \($0.recordedLength ?? "")" }
                lines.append("folded: \(section.foldLabel(unfolded: false)) (help: \(ClipSection.showHelp)): \(names.joined(separator: ", "))")
            }
        }
        return lines
    }
}

