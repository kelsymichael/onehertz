import AppKit
import OneHertzCore
import SwiftUI

/// The overview's details, drawn once for both hosts: the menu-bar panel's opened strip
/// (`.panel`, as it always looked) and the window's "Stats & Display" popover (`.sidebar`,
/// named for where it first was: the heading, three figures, the 14-day chart with its
/// note, the hour of day and the apps). The charts (`OverviewBars`, `OverviewApps`) are the
/// same views in both.
struct OverviewDetails: View, Equatable {
    enum Style { case panel, sidebar }

    let stats: UsageStats
    /// Per-app time across the library; nil while the logs are being read.
    let apps: [SessionContext.App]?
    let calendar: Calendar
    let style: Style
    /// The apps that have a filter chip: their rows are marked. A value, so it is compared.
    var filteredApp: Set<String> = []
    /// Toggles an app's chip: with it the app rows are buttons. Not compared (only whether
    /// there is one), so it must not depend on anything but where it writes: a row only
    /// names its app, and `filteredApp` says whether the chip is on.
    var setFilter: ((String) -> Void)? = nil

    /// Equal values draw the same, which lets `.equatable()` skip the redraw a recording
    /// causes every second in the views around this one.
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.stats == rhs.stats && lhs.apps == rhs.apps && lhs.calendar == rhs.calendar && lhs.style == rhs.style
            && lhs.filteredApp == rhs.filteredApp && (lhs.setFilter == nil) == (rhs.setFilter == nil)
    }

    static let activityTitle = "Activity (\(UsageStats.dayCount) days)"
    static let timeOfDayTitle = "Time of day"
    static let appsTitle = "Apps in front"
    /// Beside the apps' title where a click on a row filters the clips.
    static let appsHint = "Click to filter"
    /// The hours the time-of-day chart names under its bars.
    static let axis = ["12A", "6A", "12P", "6P"]

    var body: some View {
        switch style {
        case .panel: panelBody
        case .sidebar: sidebarBody
        }
    }

    // MARK: Menu-bar panel (unchanged look)

    private var panelBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(OverviewStrip.totals(stats))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            section(Self.timeOfDayTitle) {
                OverviewBars(
                    values: stats.hours,
                    labels: (0..<24).map { $0 % 6 == 0 ? OverviewStrip.hourName($0) : "" },
                    help: Self.hourHelp(stats), highlight: stats.busiestHour, height: 36)
            }
            section(Self.appsTitle) { OverviewApps(apps: apps, style: .panel) }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
    }

    // MARK: The window's popover

    /// One ground, one kind of section. The three figures are tiles; the charts and the
    /// apps lie straight on the popover's ground under their titles, a hairline between
    /// one and the next. (The 14-day chart alone used to be in a card.) Small words are the
    /// secondary text colour: the tertiary one works out at under 2:1 on this ground.
    private var sidebarBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(OverviewStrip.title)
                        .font(.paneFont(10.5, .semibold))
                        .textCase(.uppercase)
                        .tracking(0.5)
                    Spacer(minLength: 4)
                    Text(Self.daysLogged(stats)).font(.paneFont(10.5))
                }
                .foregroundStyle(.secondary)
                .lineLimit(1)
                HStack(spacing: 6) {
                    ForEach(OverviewStrip.figures(stats), id: \.title) { figure in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(figure.title)
                                .font(.paneFont(10))
                                .foregroundStyle(.secondary)
                            Text(figure.value)
                                .font(.paneFont(13, .semibold))
                                .monospacedDigit()
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.card))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.edge))
                        .help(figure.help)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            sectionLine
            VStack(alignment: .leading, spacing: 8) {
                chartTitle(Self.activityTitle, note: Self.activityNote(stats))
                OverviewBars(
                    values: stats.days.map(\.seconds), labels: nil,
                    help: stats.days.map { "\(OverviewStrip.dayName($0.start, calendar)): \(UsageStats.duration($0.seconds))" },
                    highlight: Self.busiestDay(stats), height: 44, spacing: 4)
                Text(OverviewStrip.totals(stats))
                    .font(.paneFont(11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            sectionLine
            VStack(alignment: .leading, spacing: 8) {
                chartTitle(Self.timeOfDayTitle, note: Self.peakText(stats))
                OverviewBars(
                    values: stats.hours, labels: nil, help: Self.hourHelp(stats),
                    highlight: stats.busiestHour, height: 44, spacing: 3)
                HStack {
                    ForEach(Array(Self.axis.enumerated()), id: \.offset) { index, name in
                        if index > 0 { Spacer(minLength: 0) }
                        Text(name)
                    }
                }
                .font(.paneFont(9.5).monospaced())
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            }
            sectionLine
            VStack(alignment: .leading, spacing: 8) {
                // The rows are buttons only where there is a filter to set, and say so.
                chartTitle(Self.appsTitle, note: setFilter != nil && apps?.isEmpty == false ? Self.appsHint : nil)
                OverviewApps(apps: apps, style: .sidebar, filteredApp: filteredApp, setFilter: setFilter)
            }
        }
    }

    private var sectionLine: some View {
        Rectangle().fill(Palette.line).frame(height: 1)
    }

    private func chartTitle(_ title: String, note: String?) -> some View {
        HStack {
            Text(title).font(.paneFont(11.5, .medium))
            Spacer(minLength: 4)
            if let note { Text(note).font(.paneFont(10.5)).foregroundStyle(.secondary) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }

    // MARK: Text

    /// "10 days logged": the days with a recording.
    static func daysLogged(_ stats: UsageStats) -> String {
        "\(stats.activeDays) \(stats.activeDays == 1 ? "day" : "days") logged"
    }

    /// "avg 16 min · max 58 min" over the days of the chart with a recording.
    static func activityNote(_ stats: UsageStats) -> String {
        let active = stats.days.map(\.seconds).filter { $0 > 0 }
        guard let most = active.max() else { return "nothing recorded" }
        let average = active.reduce(0, +) / Double(active.count)
        return "avg \(UsageStats.duration(average)) · max \(UsageStats.duration(most))"
    }

    /// "Peak 11 AM", or "nothing recorded".
    static func peakText(_ stats: UsageStats) -> String {
        stats.busiestHour.map { "Peak \(OverviewStrip.hourName($0))" } ?? "nothing recorded"
    }

    /// The index of the day of the chart with the most recorded; nil when none.
    static func busiestDay(_ stats: UsageStats) -> Int? {
        guard let most = stats.days.map(\.seconds).max(), most > 0 else { return nil }
        return stats.days.firstIndex { $0.seconds == most }
    }

    private static func hourHelp(_ stats: UsageStats) -> [String] {
        (0..<24).map { "\(OverviewStrip.hourName($0)): \(UsageStats.duration(stats.hours[$0]))" }
    }

    /// What a person reads in the sidebar's overview, in order. App names only.
    /// With `filters`, the app rows are buttons, and the one the clips are filtered by is marked.
    static func sidebarLabels(
        stats: UsageStats, apps: [SessionContext.App]?, calendar: Calendar, filters: Bool = false, filteredApp: Set<String> = []
    ) -> [String] {
        var lines = ["overview: \(daysLogged(stats))"]
        lines.append("  " + OverviewStrip.figures(stats).map { "\($0.title) \($0.value)" }.joined(separator: "; "))
        lines.append("  \(activityTitle): \(activityNote(stats))")
        lines.append("  last \(UsageStats.dayCount) days: " + stats.days.map { "\(OverviewStrip.dayLetter($0.start, calendar)) \(UsageStats.duration($0.seconds))" }.joined(separator: ", "))
        lines.append("  \(OverviewStrip.totals(stats))")
        lines.append("  \(timeOfDayTitle): \(peakText(stats)) (\(axis.joined(separator: " ")))")
        if let apps {
            lines.append("  \(appsTitle): " + (apps.isEmpty ? OverviewStrip.noApps : apps.prefix(OverviewStrip.appCount).map { "\($0.name) \(UsageStats.duration(Double($0.seconds)))" }.joined(separator: ", ")))
            if filters {
                if !apps.isEmpty { lines.append("    hint: \(appsHint)") }
                lines += apps.prefix(OverviewStrip.appCount).map { app in
                    let isFiltered = filteredApp.contains(app.name)
                    return "    button: \(app.name)\(isFiltered ? " [filtering]" : "") (help: \(OverviewApps.help(app.name, isFiltered: isFiltered)))"
                }
            }
        } else {
            lines.append("  \(appsTitle): \(OverviewStrip.readingApps)")
        }
        return lines
    }
}

/// The apps in front the longest: the top few, each bar scaled to the top app. Names only,
/// never a window title.
struct OverviewApps: View {
    enum Style { case panel, sidebar }

    let apps: [SessionContext.App]?
    let style: Style
    var filteredApp: Set<String> = []
    var setFilter: ((String) -> Void)? = nil

    /// What a click on an app's row does.
    static func help(_ name: String, isFiltered: Bool) -> String {
        isFiltered ? "Remove the \(name) filter" : "Show only the clips that used \(name)"
    }

    var body: some View {
        if let apps {
            if apps.isEmpty {
                Text(OverviewStrip.noApps).font(.callout).foregroundStyle(.secondary)
            } else {
                let most = Double(apps.first?.seconds ?? 1)
                VStack(spacing: rowSpacing) {
                    ForEach(Array(apps.prefix(OverviewStrip.appCount).enumerated()), id: \.offset) { _, app in
                        switch style {
                        case .panel: panelRow(app, most: most)
                        case .sidebar:
                            OverviewAppRow(app: app, most: most, isFiltered: filteredApp.contains(app.name), setFilter: setFilter)
                        }
                    }
                }
            }
        } else {
            let reading = Text(OverviewStrip.readingApps).font(.callout).foregroundStyle(.secondary)
            switch style {
            case .panel: reading
            case .sidebar:
                // The popover keeps the height it opened at (see `CaptureDetails`), so the
                // rows still being read hold their room: a full list's rows, not drawn,
                // with the words at their head. A shorter list leaves room to spare; a
                // longer one cannot arrive.
                // A button where the real rows are buttons, so it is their height.
                let press: ((String) -> Void)? = setFilter == nil ? nil : { _ in }
                VStack(spacing: rowSpacing) {
                    ForEach(0..<OverviewStrip.appCount, id: \.self) { _ in
                        OverviewAppRow(app: SessionContext.App(name: " ", seconds: 0), most: 1, setFilter: press)
                    }
                }
                .hidden()
                .accessibilityHidden(true)
                .overlay(alignment: .topLeading) { reading }
            }
        }
    }

    private var rowSpacing: CGFloat { style == .panel ? 5 : 8 }

    private func panelRow(_ app: SessionContext.App, most: Double) -> some View {
        HStack(spacing: 8) {
            Text(app.name)
                .lineLimit(1)
                .frame(width: 84, alignment: .leading)
            GeometryReader { room in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Palette.length.opacity(0.75))
                    .frame(width: max(2, room.size.width * Double(app.seconds) / max(1, most)))
                    .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 8)
            Text(UsageStats.duration(Double(app.seconds)))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 70, alignment: .trailing)
        }
        .font(.callout)
    }
}

/// One app in the popover's "Apps in front": its name, its time and a bar scaled to the top
/// app. With a filter to set it is a button that toggles the app's chip: the row is marked
/// while the chip is on, and lights under the pointer, which is the row's own state.
struct OverviewAppRow: View {
    let app: SessionContext.App
    let most: Double
    var isFiltered = false
    var setFilter: ((String) -> Void)? = nil
    @State private var pointerIsOver = false

    var body: some View {
        if let setFilter {
            Button { setFilter(app.name) } label: { row.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .onHover { pointerIsOver = $0 }
                .help(OverviewApps.help(app.name, isFiltered: isFiltered))
                .accessibilityAddTraits(isFiltered ? .isSelected : [])
        } else {
            row
        }
    }

    private var row: some View {
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                Text(app.name)
                    .font(.paneFont(11.5, isFiltered ? .semibold : .medium))
                    .foregroundStyle(isFiltered ? Color.accentColor : Color.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if isFiltered {
                    Image(systemName: "line.3.horizontal.decrease.circle.fill")
                        .font(.paneFont(10.5))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 4)
                Text(UsageStats.duration(Double(app.seconds)))
                    .font(.paneFont(10.5))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            GeometryReader { room in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.well)
                    Capsule()
                        .fill(isFiltered ? Color.accentColor : Palette.length.opacity(0.75))
                        .frame(width: max(6, room.size.width * Double(app.seconds) / max(1, most)))
                }
            }
            .frame(height: 6)
        }
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isFiltered || pointerIsOver ? Palette.hover : .clear)
                .padding(.horizontal, -6)
                .padding(.vertical, -4))
        .accessibilityElement(children: .combine)
    }
}

/// A row of bars, the tallest at full height, with a name under some of them when given.
struct OverviewBars: View {
    let values: [Double]
    let labels: [String]?
    let help: [String]
    let highlight: Int?
    let height: CGFloat
    var spacing: CGFloat = 3

    var body: some View {
        let most = max(values.max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: spacing) {
            ForEach(values.indices, id: \.self) { index in
                VStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(values[index] > 0 ? Palette.length.opacity(index == highlight ? 1 : 0.6) : Palette.well)
                        .frame(height: values[index] > 0 ? max(3, height * values[index] / most) : 2)
                        .frame(height: height, alignment: .bottom)
                    if let labels {
                        Text(labels[index])
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .fixedSize()
                            .frame(height: 11)
                            .frame(maxWidth: 4)
                    }
                }
                .frame(maxWidth: .infinity)
                .help(help[index])
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(help[index])
            }
        }
    }
}

