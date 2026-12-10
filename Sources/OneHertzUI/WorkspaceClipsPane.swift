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
    let selection: WorkspaceSelection
    /// A clip drawn hovered whatever the pointer does: for a tool that draws one state. The
    /// pointer itself is a card's own `@State`, so a hover never redraws the panel.
    let hovered: Recording.ID?
    /// Each section's clip ids, as handed in with the sections (made once with them).
    let sectionIDs: [[Recording.ID]]
    /// The days whose short clips are opened out.
    @Binding var unfolded: Set<Date>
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

    static let noMatchTitle = "No clips match"
    static let noMatchText = "Nothing here has all of those words. Clear the search field to see every clip."
    static let clearFilterTitle = "Clear Filter"
    static let heading = "Clips"
    static let filterTitle = "Filter"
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
            Text(Self.heading)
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
            filterMenu
        }
        .padding(.horizontal, Self.sidePadding)
        .frame(height: Self.headerHeight)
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
            Label(Self.filterTitle, systemImage: "line.3.horizontal.decrease")
                .font(.paneFont(11.5, .medium))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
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
            ForEach(sections) { section in
                let isUnfolded = section.day.map(unfolded.contains) ?? false
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    SectionHeading(section: section)
                    Spacer(minLength: 0)
                    // A day's clips as one video: all the clips under the heading, folded ones too.
                    let together = section.day == nil ? [] : SessionText.recordings(section.clips)
                    if !together.isEmpty {
                        SessionButton(
                            recordings: together, speed: speed, session: session,
                            existing: SessionMatch.existing(for: together, speed: speed, in: sessions),
                            make: actions.makeSession, play: actions.openSession)
                    }
                }
                .padding(.horizontal, Self.sidePadding - 2)
                .padding(.top, section.title == nil ? 0 : 6)
                .padding(.bottom, section.title == nil ? 0 : 4)
                // The videos made from this day, at its head, above its clips in both layouts.
                if let day = section.day, let made = sessionRows[day] {
                    VStack(spacing: 6) {
                        ForEach(made) { copy in
                            SessionRow(
                                copy: copy, isSelected: copy.id == selectedSession, select: { selectSession(copy) },
                                play: actions.openSession, reveal: actions.revealSession)
                        }
                    }
                    .padding(.horizontal, Self.sidePadding)
                    .padding(.bottom, WorkspaceMetrics.cardGap)
                }
                // The fold's row stays right under the heading, shut or open, so the same
                // place that opened the short clips folds them away again.
                if !section.folded.isEmpty {
                    FoldRow(section: section, isUnfolded: isUnfolded) {
                        guard let day = section.day else { return }
                        unfolded = isUnfolded ? unfolded.subtracting([day]) : unfolded.union([day])
                    }
                    .padding(.horizontal, Self.sidePadding)
                    .padding(.bottom, WorkspaceMetrics.cardGap)
                }
                let clips = section.shown(unfolded: isUnfolded)
                if layout == .grid {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: WorkspaceMetrics.cardMinimumWidth), spacing: WorkspaceMetrics.cardGap, alignment: .top)],
                        alignment: .leading, spacing: WorkspaceMetrics.cardGap
                    ) {
                        ForEach(clips, id: \.recording.id) { clip in
                            WorkspaceClipCard(
                                clip: clip, isSelected: selection.isSelected(clip.recording), isHovered: hovered == clip.recording.id,
                                actions: actions, select: { select(clip.recording) },
                                playback: playback(clip.recording), speed: speed, focus: playing,
                                make: { actions.make(clip.recording, .share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight)) })
                        }
                    }
                    .padding(.horizontal, Self.sidePadding)
                } else {
                    VStack(spacing: 2) {
                        ForEach(clips, id: \.recording.id) { clip in
                            WorkspaceClipRow(
                                clip: clip, isSelected: selection.isSelected(clip.recording), isHovered: hovered == clip.recording.id,
                                actions: actions, select: { select(clip.recording) })
                        }
                    }
                    .padding(.horizontal, Self.sidePadding - 6)
                }
            }
            Color.clear.frame(height: 16)
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var empty: some View {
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
                    .controlSize(.small)
                    .padding(.top, 6)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    static func labels(
        sections: [ClipSection], isLibraryEmpty: Bool, query: String, filters: ClipFilters = ClipFilters(), appChoices: [String] = [], displayChoices: [String] = [],
        layout: ClipLayout, notice: RecorderModel.Notice?,
        selected: Set<Recording.ID> = [], speed: ShareExporter.Speed = .x60, session: SessionExport? = nil,
        sessions: [SessionCopy] = [], sessionRows: [Date: [SessionCopy]] = [:], selectedSession: SessionCopy.ID? = nil
    ) -> [String] {
        var lines: [String] = []
        if let notice { lines.append("notice: \(notice.text)") }
        lines.append("header: \(heading.uppercased())\(WorkspaceClipText.summary(sections).map { " · \($0)" } ?? "")")
        if !isLibraryEmpty {
            let apps = appChoices.isEmpty ? OverviewStrip.noApps : appChoices.map { "\($0)\(filters.apps.contains($0) ? " [on]" : "")" }.joined(separator: ", ")
            let states = ClipFilters.State.allCases.map { "\($0.title)\(filters.states.contains($0) ? " [on]" : "")" }.joined(separator: ", ")
            func tick(_ title: String, _ on: Bool) -> String { "\(title)\(on ? " [on]" : "")" }
            let days = ClipFilters.Day.allCases.map { tick($0.title, filters.days.contains($0)) }.joined(separator: ", ")
            let lengths = ClipFilters.Length.allCases.map { tick($0.title, filters.lengths.contains($0)) }.joined(separator: ", ")
            let displays = showsDisplays(displayChoices)
                ? "; \(displayTitle): " + displayChoices.map { tick($0, filters.displays.contains($0)) }.joined(separator: ", ") : ""
            lines.append("menu: \(filterTitle) (\(appsTitle): \(apps); \(dayTitle): \(days); \(lengthTitle): \(lengths)\(displays); \(states), \(tick(ClipFilters.Chip.agentTitle, filters.agentInput)))")
            if !filters.isEmpty {
                lines.append("chips: " + filters.chips.map { "\($0.title) ×" }.joined(separator: ", "))
                lines += filters.chips.map { "  button: \($0.title) × (\(removeLabel($0)))" }
                if filters.chips.count > 1 { lines.append("  button: \(clearAllTitle)") }
            }
        }
        if sections.isEmpty {
            let words = query.isEmpty ? "" : " for \"\(query)\""
            return lines + (isLibraryEmpty ? ClipsPane.emptyLabels : ["empty: \(noMatchTitle)\(words) / \(filters.isEmpty ? noMatchText : noMatchChipsText) / button: \(clearFilterTitle)"])
        }
        lines.append("layout: \(layout.rawValue); click selects, ⌘-click adds or removes, ⇧-click selects a range, double-click plays, click on empty space clears; hover or selected: round play button (grid)")
        for section in sections {
            if let title = section.title { lines.append("day: \(title) · \(section.total ?? "")") }
            let together = section.day == nil ? [] : SessionText.recordings(section.clips)
            if !together.isEmpty {
                if let session, session.recordings == Set(together.map(\.id)) {
                    lines.append("  \(SessionText.progress(session.fraction))")
                } else {
                    let existing = SessionMatch.existing(for: together, speed: speed, in: sessions)
                    lines.append("  " + SessionButton.labelLine(recordings: together, speed: speed, session: session, existing: existing))
                }
            }
            if let day = section.day, let made = sessionRows[day] {
                for copy in made { lines += SessionRow.labels(copy, selected: copy.id == selectedSession).map { "  " + $0 } }
            }
            for clip in section.shown(unfolded: false) {
                let isSelected = selected.contains(clip.recording.id)
                lines.append("clip: \(clip.headline)\(isSelected ? " [selected]" : "")")
                if layout == .grid {
                    lines.append("  \(clip.recordedLength.map { "\($0) · " } ?? "")\(WorkspaceClipText.infoLabel(clip))")
                } else {
                    lines.append("  \(clip.recordedLength.map { "\($0) · " } ?? "")\(clip.detail(grouped: true)) · \(clip.size)\(clip.tags.isEmpty ? "" : " " + clip.tags.map { "[\($0.text)]" }.joined(separator: " "))")
                }
                if layout == .grid, let line = CardPlayMode.mode(for: clip, speed: speed).label(speed: speed) { lines.append("  \(line)") }
                if let export = clip.export { lines.append("  making a copy: \(Int((export.fraction * 100).rounded()))%") }
                if clip.recording.isInProgress { lines.append("  picture: live preview") }
                lines.append("  help: \(clip.lengthHelp)")
                lines.append("  \(WorkspaceClipText.menuLabel(clip))")
            }
            if !section.folded.isEmpty {
                let names = section.clips.filter { section.folded.contains($0.recording.id) }.map { "\($0.headline) \($0.recordedLength ?? "")" }
                lines.append("folded: \(section.foldLabel(unfolded: false)) (help: \(ClipSection.showHelp)): \(names.joined(separator: ", "))")
            }
        }
        return lines
    }
}

