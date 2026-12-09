import AppKit
import OneHertzCore
import SwiftUI

/// The overview's details, drawn once for both hosts: the menu-bar panel's opened strip
/// (`.panel`, as it always looked) and the workspace's sidebar and popover (`.sidebar`: the
/// heading, three figures, the 14-day chart with its note, the hour of day and the apps).
/// The charts (`OverviewBars`, `OverviewApps`) are the same views in both.
struct OverviewDetails: View, Equatable {
    enum Style { case panel, sidebar }

    let stats: UsageStats
    /// Per-app time across the library; nil while the logs are being read.
    let apps: [SessionContext.App]?
    let calendar: Calendar
    let style: Style

    /// Equal values draw the same, which lets `.equatable()` skip the redraw a recording
    /// causes every second in the views around this one.
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.stats == rhs.stats && lhs.apps == rhs.apps && lhs.calendar == rhs.calendar && lhs.style == rhs.style
    }

    static let activityTitle = "Activity (\(UsageStats.dayCount) days)"
    static let timeOfDayTitle = "Time of day"
    static let appsTitle = "Apps in front"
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

    // MARK: Workspace sidebar and popover

    private var sidebarBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(OverviewStrip.title)
                        .font(.paneFont(10.5, .semibold))
                        .textCase(.uppercase)
                        .tracking(0.5)
                    Spacer(minLength: 4)
                    Text(Self.daysLogged(stats)).font(.paneFont(10))
                }
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                HStack(spacing: 6) {
                    ForEach(OverviewStrip.figures(stats), id: \.title) { figure in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(figure.title)
                                .font(.paneFont(10))
                                .foregroundStyle(.tertiary)
                            Text(figure.value)
                                .font(.paneFont(12.5, .semibold))
                                .monospacedDigit()
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.card))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.edge))
                        .help(figure.help)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                chartTitle(Self.activityTitle, note: Self.activityNote(stats))
                OverviewBars(
                    values: stats.days.map(\.seconds), labels: nil,
                    help: stats.days.map { "\(OverviewStrip.dayName($0.start, calendar)): \(UsageStats.duration($0.seconds))" },
                    highlight: Self.busiestDay(stats), height: 40, spacing: 4)
                Text(OverviewStrip.totals(stats))
                    .font(.paneFont(10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.edge))
            VStack(alignment: .leading, spacing: 6) {
                chartTitle(Self.timeOfDayTitle, note: Self.peakText(stats))
                OverviewBars(
                    values: stats.hours, labels: nil, help: Self.hourHelp(stats),
                    highlight: stats.busiestHour, height: 50, spacing: 3)
                HStack {
                    ForEach(Array(Self.axis.enumerated()), id: \.offset) { index, name in
                        if index > 0 { Spacer(minLength: 0) }
                        Text(name)
                    }
                }
                .font(.paneFont(9.5).monospaced())
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 8) {
                chartTitle(Self.appsTitle, note: nil)
                OverviewApps(apps: apps, style: .sidebar)
            }
        }
    }

    private func chartTitle(_ title: String, note: String?) -> some View {
        HStack {
            Text(title).font(.paneFont(11, .medium))
            Spacer(minLength: 4)
            if let note { Text(note).font(.paneFont(10)).foregroundStyle(.tertiary) }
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
    static func sidebarLabels(stats: UsageStats, apps: [SessionContext.App]?, calendar: Calendar) -> [String] {
        var lines = ["overview: \(daysLogged(stats))"]
        lines.append("  " + OverviewStrip.figures(stats).map { "\($0.title) \($0.value)" }.joined(separator: "; "))
        lines.append("  \(activityTitle): \(activityNote(stats))")
        lines.append("  last \(UsageStats.dayCount) days: " + stats.days.map { "\(OverviewStrip.dayLetter($0.start, calendar)) \(UsageStats.duration($0.seconds))" }.joined(separator: ", "))
        lines.append("  \(OverviewStrip.totals(stats))")
        lines.append("  \(timeOfDayTitle): \(peakText(stats)) (\(axis.joined(separator: " ")))")
        if let apps {
            lines.append("  \(appsTitle): " + (apps.isEmpty ? OverviewStrip.noApps : apps.prefix(OverviewStrip.appCount).map { "\($0.name) \(UsageStats.duration(Double($0.seconds)))" }.joined(separator: ", ")))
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

    var body: some View {
        if let apps {
            if apps.isEmpty {
                Text(OverviewStrip.noApps).font(.callout).foregroundStyle(.secondary)
            } else {
                let most = Double(apps.first?.seconds ?? 1)
                VStack(spacing: style == .panel ? 5 : 8) {
                    ForEach(Array(apps.prefix(OverviewStrip.appCount).enumerated()), id: \.offset) { _, app in
                        switch style {
                        case .panel: panelRow(app, most: most)
                        case .sidebar: sidebarRow(app, most: most)
                        }
                    }
                }
            }
        } else {
            Text(OverviewStrip.readingApps).font(.callout).foregroundStyle(.secondary)
        }
    }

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

    private func sidebarRow(_ app: SessionContext.App, most: Double) -> some View {
        VStack(spacing: 4.5) {
            HStack(spacing: 8) {
                Text(app.name)
                    .font(.paneFont(11.5, .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Text(UsageStats.duration(Double(app.seconds)))
                    .font(.paneFont(10.5))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .fixedSize()
            }
            GeometryReader { room in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.well)
                    Capsule()
                        .fill(Palette.length.opacity(0.75))
                        .frame(width: max(6, room.size.width * Double(app.seconds) / max(1, most)))
                }
            }
            .frame(height: 6)
        }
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

