import AppKit
import OneHertzCore
import SwiftUI

/// The columns of the list layout's table, what a click on a heading sorts by, and which
/// columns the centre column's width has room for.
enum ClipTable {
    enum Column: CaseIterable {
        case title, date, length, size, copies

        var heading: String {
            switch self {
            case .title: "Title"
            case .date: "Date"
            case .length: "Length"
            case .size: "Size"
            case .copies: "Copies"
            }
        }

        /// The two orders a column sorts by: the first is the one a first click picks.
        var orders: (first: ClipSort, second: ClipSort)? {
            switch self {
            case .date: (.newest, .oldest)
            case .length: (.longest, .shortest)
            case .size: (.largest, .smallest)
            case .title, .copies: nil
            }
        }
    }

    /// The sort a click on `column` asks for: its first order, or the other when it is
    /// already sorted by it. Nil for a column that does not sort.
    static func sort(afterClicking column: Column, current: ClipSort) -> ClipSort? {
        guard let orders = column.orders else { return nil }
        return current == orders.first ? orders.second : orders.first
    }

    /// Which way the sorted column runs: true for the large or recent end first.
    static func indicator(_ column: Column, sort: ClipSort) -> Bool? {
        guard let orders = column.orders else { return nil }
        if sort == orders.first { return true }
        if sort == orders.second { return false }
        return nil
    }

    /// The columns drawn at a width of the centre column: Copies go first, then Size, then
    /// the date loses its time. Title and Length always stay.
    struct Fit: Equatable {
        var showsCopies: Bool
        var showsSize: Bool
        var shortDate: Bool

        static let copiesFrom: CGFloat = 660
        static let sizeFrom: CGFloat = 560
        static let fullDateFrom: CGFloat = 480

        static func at(width: CGFloat) -> Fit {
            Fit(showsCopies: width >= copiesFrom, showsSize: width >= sizeFrom, shortDate: width < fullDateFrom)
        }

        var columns: [Column] {
            [.title, .date, .length] + (showsSize ? [.size] : []) + (showsCopies ? [.copies] : [])
        }
    }

    /// A column that comes or goes with the width slides by its own width at the table's
    /// trailing edge, as the columns before it do: a fade left it standing where the others
    /// were moving to, text over text.
    static var columnTransition: AnyTransition { .move(edge: .trailing) }

    static let rowHeight: CGFloat = 38
    static let headerHeight: CGFloat = 28
    static let fullDateWidth: CGFloat = 140
    static let shortDateWidth: CGFloat = 76
    static let lengthWidth: CGFloat = 64
    static let sizeWidth: CGFloat = 72
    static let copiesWidth: CGFloat = 130
    static let gap: CGFloat = 12

    /// "Today 11:06 AM", "Yesterday 2:25 PM", "Dec 8, 9:14 AM"; short, the day alone.
    static func dateText(_ date: Date?, short: Bool, now: Date, calendar: Calendar) -> String {
        guard let date else { return "" }
        let day: String
        let isNear: Bool
        if calendar.isDate(date, inSameDayAs: now) {
            day = "Today"; isNear = true
        } else if let before = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: before) {
            day = "Yesterday"; isNear = true
        } else {
            var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
            if calendar.component(.year, from: date) != calendar.component(.year, from: now) { style = style.year() }
            style.timeZone = calendar.timeZone
            day = date.formatted(style); isNear = false
        }
        if short { return day }
        return day + (isNear ? " " : ", ") + Format.time(date)
    }

    /// The copy tags, or one count when there are too many for the column.
    static func copyTags(_ clip: Clip) -> [Clip.Tag] {
        let copies = clip.tags.filter { $0.kind == .copy }
        return copies.count > 3 ? clip.compactTags.filter { $0.kind == .copy } : copies
    }

    static func warnings(_ clip: Clip) -> [Clip.Tag] { clip.tags.filter { $0.kind == .warning } }

    /// The table as words: the headings (the sorted one marked) and one line per row.
    @MainActor
    static func labels(
        clips: [Clip], sort: ClipSort, selected: Set<Recording.ID>, width: CGFloat = 1000, now: Date, calendar: Calendar,
        projects: [ProjectList.Project] = []
    ) -> [String] {
        let fit = Fit.at(width: width)
        var lines = ["table: click a heading to sort, a second click reverses; click selects, ⌘-click adds or removes, ⇧-click selects a range, double-click plays, click on empty space clears"]
        let headings = fit.columns.map { column -> String in
            guard let down = indicator(column, sort: sort) else { return column.heading }
            return "[\(column.heading) \(down ? "▼" : "▲")]"
        }
        lines.append("headings: " + headings.joined(separator: " | "))
        for clip in clips {
            var cells = ["\(clip.headline)\(clip.isFavorite ? " [favorite]" : "")\(ProjectText.markLabel(clip, in: projects).map { " " + $0 } ?? "")\(selected.contains(clip.recording.id) ? " [selected]" : "")"]
            cells += warnings(clip).map { "[\($0.text)]" }
            var line = "row: " + cells.joined(separator: " ")
            for column in fit.columns {
                switch column {
                case .title: break
                case .date: line += " | " + dateText(clip.recording.created, short: fit.shortDate, now: now, calendar: calendar)
                case .length: line += " | " + (clip.recordedLength ?? "-")
                case .size: line += " | " + clip.size
                case .copies: line += " | " + copyTags(clip).map { "[\($0.text)]" }.joined(separator: " ")
                }
            }
            if let export = clip.export { line += " | making a copy: \(Int((export.fraction * 100).rounded()))%" }
            if clip.recording.isInProgress { line += " | live preview" }
            lines.append(line)
        }
        if let first = clips.first {
            lines.append("every row: help: its time, recorded length, size and copies; \(WorkspaceClipText.menuLabel(first, projects: projects))")
        }
        return lines
    }
}

/// The list layout: a heading row that stays put, then one slim row per clip.
struct WorkspaceClipTable: View {
    let clips: [Clip]
    let sort: ClipSort
    let setSort: (ClipSort) -> Void
    let selection: WorkspaceSelection
    let hovered: Recording.ID?
    var now = Date()
    var calendar = Calendar.current
    let actions: MenuActions
    let select: (Recording) -> Void
    let clearSelection: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let fit = ClipTable.Fit.at(width: proxy.size.width)
            VStack(spacing: 0) {
                ClipTableHeader(fit: fit, sort: sort, setSort: setSort)
                Rectangle().fill(Palette.line).frame(height: 1)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(clips, id: \.recording.id) { clip in
                            ClipTableRow(
                                clip: clip, fit: fit, isSelected: selection.isSelected(clip.recording),
                                isHovered: hovered == clip.recording.id, now: now, calendar: calendar,
                                actions: actions, select: { select(clip.recording) })
                            Rectangle().fill(Palette.line).frame(height: 0.5).padding(.leading, WorkspaceClipsPane.sidePadding)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: max(0, proxy.size.height - ClipTable.headerHeight - 1), alignment: .topLeading)
                    // Behind the rows, not around them: a click that lands on a row never reaches it.
                    .background(Color.clear.contentShape(Rectangle()).onTapGesture { clearSelection() })
                }
            }
        }
        // The cells are placed inside the table, so when a side panel comes or goes they
        // glide with its edges and not each from its own place in the window.
        .geometryGroup()
    }
}

/// The column headings: a button for each column that sorts, with a chevron on the sorted one.
struct ClipTableHeader: View {
    let fit: ClipTable.Fit
    let sort: ClipSort
    let setSort: (ClipSort) -> Void

    var body: some View {
        HStack(spacing: ClipTable.gap) {
            ForEach(fit.columns, id: \.self) { column in
                cell(column)
            }
        }
        .padding(.horizontal, WorkspaceClipsPane.sidePadding)
        .frame(height: ClipTable.headerHeight)
        .background(Palette.canvas)
    }

    @ViewBuilder
    private func cell(_ column: ClipTable.Column) -> some View {
        let trailing = column == .length || column == .size
        let label = HStack(spacing: 3) {
            if trailing { Spacer(minLength: 0) }
            Text(column.heading)
            if let down = ClipTable.indicator(column, sort: sort) {
                Image(systemName: down ? "chevron.down" : "chevron.up")
                    .font(.paneFont(8.5, .bold))
                    .accessibilityHidden(true)
            }
            if !trailing { Spacer(minLength: 0) }
        }
        .font(.paneFont(11.5, .semibold))
        .foregroundStyle(ClipTable.indicator(column, sort: sort) == nil ? Color.secondary : Color.primary)
        .lineLimit(1)
        Group {
            if column.orders != nil, let next = ClipTable.sort(afterClicking: column, current: sort) {
                Button { setSort(next) } label: { label.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .help("Sort by \(column.heading.lowercased()): \(next.title)")
                    .accessibilityLabel("Sort by \(column.heading.lowercased())")
                    .accessibilityAddTraits(ClipTable.indicator(column, sort: sort) == nil ? [] : .isSelected)
            } else {
                label
            }
        }
        .frame(width: Self.width(column, fit), alignment: .leading)
        .frame(maxWidth: column == .title ? .infinity : nil, alignment: .leading)
        .transition(ClipTable.columnTransition)
    }

    static func width(_ column: ClipTable.Column, _ fit: ClipTable.Fit) -> CGFloat? {
        switch column {
        case .title: nil
        case .date: fit.shortDate ? ClipTable.shortDateWidth : ClipTable.fullDateWidth
        case .length: ClipTable.lengthWidth
        case .size: ClipTable.sizeWidth
        case .copies: ClipTable.copiesWidth
        }
    }
}

/// One clip as a row of the table.
struct ClipTableRow: View {
    let clip: Clip
    let fit: ClipTable.Fit
    let isSelected: Bool
    /// Drawn hovered whatever the pointer does (a tool's snapshot).
    var isHovered = false
    var now = Date()
    var calendar = Calendar.current
    let actions: MenuActions
    let select: () -> Void

    @State private var pointerIsOver = false
    @Environment(\.projectContext) private var projectContext
    private var hovering: Bool { isHovered || pointerIsOver }
    private var project: ProjectList.Project? { ProjectText.project(of: clip.recording, in: projectContext.projects) }

    var body: some View {
        HStack(spacing: ClipTable.gap) {
            HStack(spacing: 10) {
                picture
                if clip.isFavorite {
                    Image(systemName: "star.fill")
                        .font(.paneFont(10.5))
                        .foregroundStyle(Color.orange)
                        .accessibilityLabel("Favorite")
                }
                Text(clip.headline)
                    .font(.paneFont(13, .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                ClipTags(tags: ClipTable.warnings(clip))
                    .layoutPriority(1)
                if !fit.showsCopies, let project {
                    ProjectTag(project: project, showsName: false)
                }
                Spacer(minLength: 0)
            }
            // The title is cut for its new width at once and the cell's edge, which moves
            // with the columns, uncovers or covers it: a text whose width was animated drew
            // its ellipsis apart from its words on the way, or ran on under the date.
            .transaction { $0.animation = nil }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
            Text(ClipTable.dateText(clip.recording.created, short: fit.shortDate, now: now, calendar: calendar))
                .font(.paneFont(12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: ClipTableHeader.width(.date, fit), alignment: .leading)
            Text(clip.recordedLength ?? "–")
                .font(.paneMonoFont(12, .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: ClipTable.lengthWidth, alignment: .trailing)
            if fit.showsSize {
                Text(clip.size)
                    .font(.paneMonoFont(12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: ClipTable.sizeWidth, alignment: .trailing)
                    .transition(ClipTable.columnTransition)
            }
            if fit.showsCopies {
                HStack(spacing: 6) {
                    ClipTags(tags: ClipTable.copyTags(clip))
                    if let project { ProjectTag(project: project).font(.paneFont(10.5)) }
                }
                    .frame(width: ClipTable.copiesWidth, alignment: .leading)
                    .transition(ClipTable.columnTransition)
            }
        }
        .padding(.horizontal, WorkspaceClipsPane.sidePadding)
        .frame(height: ClipTable.rowHeight)
        .background(isSelected ? Palette.selectionFill : (hovering ? Palette.hover : Color.clear))
        .contentShape(Rectangle())
        .onHover { pointerIsOver = $0 }
        .onTapGesture(count: 2) {
            select()
            if clip.canPlay { actions.play(clip.recording, clip.primary) }
        }
        .simultaneousGesture(TapGesture().onEnded { select() })
        .onAppear { actions.appear(clip.recording) }
        .onDisappear { actions.disappear(clip.recording) }
        .contextMenu { WorkspaceClipText.menu(clip, actions) }
        .help(clip.lengthHelp)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(clip.headline), \(clip.title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction(named: Clip.playTitle) { if clip.canPlay { actions.play(clip.recording, clip.primary) } }
        .accessibilityAction(named: Clip.revealHelp) { actions.reveal(clip.recording) }
    }

    private var picture: some View {
        ZStack {
            ClipPicture(image: clip.details.picture, live: clip.livePicture)
            if let export = clip.export {
                Color.black.opacity(0.45)
                ProgressView(value: export.fraction)
                    .progressViewStyle(.circular)
                    .controlSize(.mini)
                    .tint(.white)
            } else if clip.recording.isInProgress {
                Circle().fill(.red).frame(width: 7, height: 7)
            }
        }
        .frame(width: 48, height: 30)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Palette.edge))
        .environment(\.colorScheme, .dark)
    }
}
