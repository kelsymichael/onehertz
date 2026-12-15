import OneHertzCore
import SwiftUI

extension WorkspaceMetrics {
    /// The centre column's width from which the clips header's Filter, sort and View carry
    /// their words, and the one from which it shows the count and size (`ClipsHeader.Fit`).
    /// Each is what its step needs under the longer of the two built-in titles,
    /// "FAVORITES" (685 and 540 pt with a count in the hundreds; "CLIPS" needs 33 less),
    /// so neither is ever cut. A project's name can be longer and is cut with an ellipsis.
    package static let clipsHeaderWordsWidth: CGFloat = 690
    package static let clipsHeaderCountWidth: CGFloat = 550
}

/// The bar over the clips: what is listed ("CLIPS", the count and size) and, beside it,
/// everything that acts on the list: the filter field (⌘F), the Filter menu's chips, the
/// sort, the View menu (grid only) and grid or list. They are directly over the results
/// they change. The field, the sort and the switch were in the window's toolbar until
/// 2026-12-15, a row and a panel's width away from the clips, and stayed there over Made
/// Videos, which none of them acts on.
///
/// It holds no state: the query and its focus belong to the panel.
struct ClipsHeader: View {
    /// "Clips", "Favorites" or a project's name.
    let title: String
    /// "16 clips · 2.32 GB" for what is listed; nil with nothing listed.
    let summary: String?
    @Binding var query: String
    var searchFocus: FocusState<Bool>.Binding
    let layout: ClipLayout
    let sort: ClipSort
    /// The chips on, and what the Filter menu offers.
    var filters = ClipFilters()
    var appChoices: [String] = []
    var displayChoices: [String] = []
    var toggleApp: (String) -> Void = { _ in }
    var toggleState: (ClipFilters.State) -> Void = { _ in }
    var toggleChip: (ClipFilters.Chip) -> Void = { _ in }
    /// The View menu's three settings, and the days the person opened or closed.
    var foldsShort = true
    var collapsesEarlier = false
    var showsTimeline = true
    @Binding var dayChoices: [Date: Bool]
    let actions: MenuActions

    static let height: CGFloat = 44

    /// What the header shows at the centre column's width, widest first. The words on
    /// Filter, the sort and View go first (their help stays), then the count and size.
    /// The title, the field, every control and the layout switch stay at every width: the
    /// field narrows (192 to 120 pt) before a long project name is cut with an ellipsis.
    ///
    /// By fixed widths and not a `ViewThatFits`: the count changes as a person types
    /// ("63 clips" becomes "2 clips"), and an arrangement chosen by what fits would swap
    /// the field for another one under the cursor. `theClipsHeaderFitsTheWidthEachStepStartsAt`
    /// holds each step to its width.
    struct Fit: Equatable {
        var showsLabels = true
        var showsSummary = true

        static let labelsFrom = WorkspaceMetrics.clipsHeaderWordsWidth
        static let summaryFrom = WorkspaceMetrics.clipsHeaderCountWidth

        static let ordered: [Fit] = [Fit(), Fit(showsLabels: false), Fit(showsLabels: false, showsSummary: false)]
        static var narrowest: Fit { ordered[ordered.count - 1] }

        static func at(width: CGFloat) -> Fit {
            Fit(showsLabels: width >= labelsFrom, showsSummary: width >= summaryFrom)
        }

        /// The narrowest column this step is drawn in.
        var from: CGFloat {
            showsLabels ? Self.labelsFrom : showsSummary ? Self.summaryFrom : WorkspaceMetrics.centreMinimumWidth
        }
    }

    var body: some View {
        GeometryReader { proxy in
            row(Fit.at(width: proxy.size.width))
                .padding(.horizontal, WorkspaceClipsPane.sidePadding)
                .frame(width: proxy.size.width, height: Self.height)
        }
        .frame(height: Self.height)
    }

    func row(_ fit: Fit) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .textCase(.uppercase)
                .font(.paneFont(11.5, .semibold))
                .tracking(0.575)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                // Room goes to the title before the field widens, so the field gives way
                // before a long project name is cut.
                .layoutPriority(1)
            if fit.showsSummary, let summary {
                Text(summary)
                    .font(.paneFont(11.5).monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .fixedSize()
            }
            Spacer(minLength: 0)
            filterField
            filterMenu(labelled: fit.showsLabels)
            sortMenu(labelled: fit.showsLabels)
            // The list is a flat table with no days: nothing in View applies to it.
            if layout == .grid { viewMenu(labelled: fit.showsLabels) }
            LayoutSwitch(layout: layout, choose: actions.setLayout)
                .fixedSize()
        }
    }

    private var filterField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.paneFont(12))
                .foregroundStyle(.secondary)
            TextField(Self.searchPrompt, text: $query)
                .textFieldStyle(.plain)
                .font(.paneFont(12))
                .focused(searchFocus)
                .help(Self.searchHelp)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.paneFont(12)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(Self.clearHelp)
                .accessibilityLabel(Self.clearTitle)
            }
        }
        .padding(.horizontal, 8)
        .frame(minWidth: WorkspaceMetrics.searchFieldMinimumWidth, idealWidth: WorkspaceMetrics.searchFieldMinimumWidth, maxWidth: WorkspaceMetrics.searchFieldWidth)
        .frame(height: ControlHeight.regular.points)
        .background(ControlMetrics.shape.fill(Palette.well))
    }

    /// Adds a chip: reachable with none on. Apps, day, length, display (only with two or
    /// more), then the states and agent input, ticked when on. Its face takes the chips'
    /// colour while any is on.
    private func filterMenu(labelled: Bool) -> some View {
        Menu {
            Section(WorkspaceClipsPane.appsTitle) {
                if appChoices.isEmpty {
                    Text(OverviewStrip.noApps)
                } else {
                    ForEach(appChoices, id: \.self) { name in
                        Toggle(name, isOn: Binding(get: { filters.apps.contains(name) }, set: { _ in toggleApp(name) }))
                    }
                }
            }
            Section(WorkspaceClipsPane.dayTitle) {
                ForEach(ClipFilters.Day.allCases, id: \.self) { day in
                    Toggle(day.title, isOn: Binding(get: { filters.days.contains(day) }, set: { _ in toggleChip(.day(day)) }))
                }
            }
            Section(WorkspaceClipsPane.lengthTitle) {
                ForEach(ClipFilters.Length.allCases, id: \.self) { length in
                    Toggle(length.title, isOn: Binding(get: { filters.lengths.contains(length) }, set: { _ in toggleChip(.length(length)) }))
                }
            }
            if WorkspaceClipsPane.showsDisplays(displayChoices) {
                Section(WorkspaceClipsPane.displayTitle) {
                    ForEach(displayChoices, id: \.self) { name in
                        Toggle(name, isOn: Binding(get: { filters.displays.contains(name) }, set: { _ in toggleChip(.display(name)) }))
                    }
                }
            }
            Section(WorkspaceClipsPane.otherTitle) {
                ForEach(ClipFilters.State.allCases, id: \.self) { state in
                    Toggle(state.title, isOn: Binding(get: { filters.states.contains(state) }, set: { _ in toggleState(state) }))
                }
                Toggle(ClipFilters.Chip.agentTitle, isOn: Binding(get: { filters.agentInput }, set: { _ in toggleChip(.agentInput) }))
            }
        } label: {
            MenuFace(
                kind: .bare, width: labelled ? nil : ControlHeight.regular.points,
                tint: filters.isEmpty ? nil : Color.accentColor, padding: 6, showsChevron: labelled
            ) {
                ControlLabel(labelled ? WorkspaceClipsPane.filterTitle : nil, symbol: "line.3.horizontal.decrease")
            }
        }
        .controlMenu()
        .fixedSize()
        .help(Self.filterHelp)
        .accessibilityLabel(WorkspaceClipsPane.filterTitle)
    }

    private func sortMenu(labelled: Bool) -> some View {
        Menu {
            Picker(Self.sortHelp, selection: Binding(get: { sort }, set: { actions.setSort($0) })) {
                ForEach(ClipSort.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            MenuFace(
                kind: .bare, width: labelled ? nil : ControlHeight.regular.points,
                tint: sort == .newest ? nil : Palette.length, padding: 6, showsChevron: labelled
            ) {
                // The words say it is the sort; the arrows stand for them where they do not fit.
                if labelled { Text(sort.shortTitle) } else { Image(systemName: "arrow.up.arrow.down") }
            }
        }
        .controlMenu()
        .fixedSize()
        .help(labelled ? Self.sortHelp : "\(Self.sortHelp): \(sort.title)")
        .accessibilityLabel(Self.sortHelp)
    }

    /// How days and short clips are drawn, ticked when on. Its settings are kept between
    /// launches. Changing "Collapse Earlier Days" lets go of the days the person opened or closed.
    private func viewMenu(labelled: Bool) -> some View {
        Menu {
            // All three are about days, and a list sorted by length or size has none: say so and
            // offer the way back, rather than three ticks that change nothing.
            if !WorkspaceClipsPane.hasDays(sort) {
                Section(WorkspaceClipsPane.noDaysTitle) {
                    Button(WorkspaceClipsPane.sortByDateTitle) { actions.setSort(.newest) }
                }
            }
            Group {
                Toggle(WorkspaceClipsPane.foldTitle, isOn: Binding(get: { foldsShort }, set: { actions.setFoldsShortClips($0) }))
                Toggle(WorkspaceClipsPane.collapseTitle, isOn: Binding(
                    get: { collapsesEarlier },
                    set: { DayRows.applyCollapse($0, choices: &dayChoices, set: actions.setCollapsesEarlierDays) }))
                Toggle(WorkspaceClipsPane.timelineTitle, isOn: Binding(get: { showsTimeline }, set: { actions.setShowsDayTimeline($0) }))
            }
            .disabled(!WorkspaceClipsPane.hasDays(sort))
        } label: {
            MenuFace(kind: .bare, width: labelled ? nil : ControlHeight.regular.points, padding: 6, showsChevron: labelled) {
                ControlLabel(labelled ? WorkspaceClipsPane.viewTitle : nil, symbol: "eye")
            }
        }
        .controlMenu()
        .fixedSize()
        .help(Self.viewHelp)
        .accessibilityLabel(WorkspaceClipsPane.viewTitle)
    }

    // MARK: Words

    static let searchPrompt = "Filter clips…"
    static let searchHelp = "Filter the clips by app, window or time (⌘F)"
    static let clearTitle = "Clear Filter"
    static let clearHelp = "Clear the filter (Escape)"
    static let sortHelp = "Sort the clips"
    static let filterHelp = "Show only some clips: by app, day, length, display, with a copy, not closed or with agent input"
    static let viewHelp = "How days and short clips are shown"

    /// The words of the header, in reading order, as the column's width draws it: the
    /// count only where it shows, and Filter, the sort and View marked where they are
    /// icons. The Filter and View menus are named only when there is something to list.
    static func labels(
        title: String, summary: String?, query: String, layout: ClipLayout, sort: ClipSort, filters: ClipFilters = ClipFilters(),
        appChoices: [String] = [], displayChoices: [String] = [], isLibraryEmpty: Bool = false,
        foldsShort: Bool = true, collapsesEarlier: Bool = false, showsTimeline: Bool = true, width: CGFloat = 1000
    ) -> [String] {
        let fit = Fit.at(width: width)
        let icon = fit.showsLabels ? "" : " [an icon]"
        func tick(_ title: String, _ on: Bool) -> String { "\(title)\(on ? " [on]" : "")" }
        var lines = ["header: \(title.uppercased())\(fit.showsSummary ? summary.map { " · \($0)" } ?? "" : "")"]
        lines.append(
            "filter field (⌘F; help: \(searchHelp)): \(query.isEmpty ? searchPrompt : query)"
                + (query.isEmpty ? "" : "; button: \(clearTitle) (help: \(clearHelp))"))
        if !isLibraryEmpty {
            let apps = appChoices.isEmpty ? OverviewStrip.noApps : appChoices.map { tick($0, filters.apps.contains($0)) }.joined(separator: ", ")
            let states = ClipFilters.State.allCases.map { tick($0.title, filters.states.contains($0)) }.joined(separator: ", ")
            let days = ClipFilters.Day.allCases.map { tick($0.title, filters.days.contains($0)) }.joined(separator: ", ")
            let lengths = ClipFilters.Length.allCases.map { tick($0.title, filters.lengths.contains($0)) }.joined(separator: ", ")
            let displays = WorkspaceClipsPane.showsDisplays(displayChoices)
                ? "; \(WorkspaceClipsPane.displayTitle): " + displayChoices.map { tick($0, filters.displays.contains($0)) }.joined(separator: ", ") : ""
            lines.append("menu: \(WorkspaceClipsPane.filterTitle) (\(WorkspaceClipsPane.appsTitle): \(apps); \(WorkspaceClipsPane.dayTitle): \(days); \(WorkspaceClipsPane.lengthTitle): \(lengths)\(displays); \(states), \(tick(ClipFilters.Chip.agentTitle, filters.agentInput)))\(icon)")
        }
        let sorts = ClipSort.allCases.map { $0 == sort ? "[\($0.title)]" : $0.title }.joined(separator: ", ")
        lines.append("sort menu: \(sorts) (shows: \(fit.showsLabels ? sort.shortTitle : "an icon"); help: \(sortHelp))")
        if !isLibraryEmpty, layout == .grid {
            let off = WorkspaceClipsPane.hasDays(sort) ? "" : "; all disabled: \(WorkspaceClipsPane.noDaysTitle); button: \(WorkspaceClipsPane.sortByDateTitle)"
            lines.append("menu: \(WorkspaceClipsPane.viewTitle) (\(tick(WorkspaceClipsPane.foldTitle, foldsShort)), \(tick(WorkspaceClipsPane.collapseTitle, collapsesEarlier)), \(tick(WorkspaceClipsPane.timelineTitle, showsTimeline))\(off))\(icon)")
        }
        lines.append("switch: [\(layout == .grid ? "grid" : "list")] grid, list")
        return lines
    }
}
