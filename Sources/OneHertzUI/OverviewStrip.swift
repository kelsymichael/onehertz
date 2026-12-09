import OneHertzCore
import SwiftUI

/// The library as numbers, on top of the clips it counts. Closed, one row: today, the last
/// seven days, the streak and a bar a day for two weeks. Clicking it (or ⌘I) opens the rest
/// in place: the totals, the hour of day, and the apps in front the longest.
struct OverviewStrip: View {
    let stats: UsageStats
    /// Per-app time across the library; nil while the logs are being read.
    let apps: [SessionContext.App]?
    let calendar: Calendar
    let isOpen: Bool
    let toggle: () -> Void
    /// The details came into view: the per-app totals are read then.
    let want: () -> Void

    static let title = "Overview"
    static let appCount = 6
    static let openHelp = "Show time of day and the apps in front"
    static let closeHelp = "Hide the details"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(alignment: .bottom, spacing: 14) {
                    ForEach(Self.figures(stats), id: \.title) { figure in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(figure.title)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(figure.value)
                                .font(.callout.weight(.semibold))
                                .monospacedDigit()
                        }
                        .lineLimit(1)
                        .fixedSize()
                        .help(figure.help)
                        .accessibilityElement(children: .combine)
                    }
                    Spacer(minLength: 0)
                    OverviewBars(
                        values: stats.days.map(\.seconds), labels: nil,
                        help: stats.days.map { "\(Self.dayName($0.start, calendar)): \(UsageStats.duration($0.seconds))" },
                        highlight: stats.days.count - 1, height: 26)
                        .frame(minWidth: 40, maxWidth: 180)
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.bottom, 4)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isOpen ? Self.closeHelp : Self.openHelp)
            if isOpen {
                Rectangle().fill(Palette.line).frame(height: 1)
                details
                    .padding(10)
                    .onAppear { want() }
            }
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.edge))
    }

    private var details: some View {
        OverviewDetails(stats: stats, apps: apps, calendar: calendar, style: .panel)
    }

    static let readingApps = "Reading the recordings' logs…"
    static let noApps = "No app was logged."

    struct Figure: Equatable {
        var title: String
        var value: String
        var help: String
    }

    /// The three numbers that are always in view.
    static func figures(_ stats: UsageStats) -> [Figure] {
        [
            Figure(title: "Today", value: UsageStats.duration(stats.todaySeconds), help: "Recorded today."),
            Figure(title: "Last 7 days", value: UsageStats.duration(stats.weekSeconds), help: "Recorded today and the six days before."),
            Figure(title: "Streak", value: stats.streak == 1 ? "1 day" : "\(stats.streak) days", help: "Days in a row with a recording, up to today."),
        ]
    }

    /// "8 h 26 min recorded on 9 days, 7 h 50 min of it with you there. Clips average 16 min; the longest ran 1 h 2 min."
    static func totals(_ stats: UsageStats) -> String {
        let days = stats.activeDays == 1 ? "1 day" : "\(stats.activeDays) days"
        // Time away is worth a clause only when there was some.
        let present = stats.seconds - stats.presentSeconds >= 60 ? ", \(UsageStats.duration(stats.presentSeconds)) of it with you there" : ""
        return "\(UsageStats.duration(stats.seconds)) recorded on \(days)\(present). "
            + "Clips average \(UsageStats.duration(stats.averageSeconds)); the longest ran \(UsageStats.duration(stats.longestSeconds))."
    }

    static func dayLetter(_ date: Date, _ calendar: Calendar) -> String {
        String(calendar.veryShortWeekdaySymbols[calendar.component(.weekday, from: date) - 1])
    }

    static func dayName(_ date: Date, _ calendar: Calendar) -> String {
        "\(calendar.shortWeekdaySymbols[calendar.component(.weekday, from: date) - 1]) \(calendar.component(.day, from: date))"
    }

    /// "12 AM", "6 AM", "12 PM", "6 PM".
    static func hourName(_ hour: Int) -> String {
        "\(hour % 12 == 0 ? 12 : hour % 12) \(hour < 12 ? "AM" : "PM")"
    }

    /// The strip as a person reads it.
    static func labels(stats: UsageStats, apps: [SessionContext.App]?, calendar: Calendar, isOpen: Bool) -> [String] {
        var lines = ["overview [\(isOpen ? "open" : "closed")] (⌘I, help: \(isOpen ? closeHelp : openHelp)): "
            + figures(stats).map { "\($0.title) \($0.value)" }.joined(separator: "; ")]
        lines.append("  last \(UsageStats.dayCount) days: " + stats.days.map { "\(dayLetter($0.start, calendar)) \(UsageStats.duration($0.seconds))" }.joined(separator: ", "))
        guard isOpen else { return lines }
        lines.append("  \(totals(stats))")
        lines.append("  time of day: " + (stats.busiestHour.map { "most at \(hourName($0))" } ?? "nothing recorded"))
        if let apps {
            lines.append("  apps in front: " + (apps.isEmpty ? noApps : apps.prefix(appCount).map { "\($0.name) \(UsageStats.duration(Double($0.seconds)))" }.joined(separator: ", ")))
        } else {
            lines.append("  apps in front: \(readingApps)")
        }
        return lines
    }
}
