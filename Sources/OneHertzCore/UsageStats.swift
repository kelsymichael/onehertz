import Foundation

/// The library as numbers: how much was recorded, when, and how it adds up by day.
///
/// Read from what the library already lists (each recording's start, length, size and
/// measured time away): no file is opened for this. A recording in progress and one with no
/// length are counted as clips and bytes but add no time.
public struct UsageStats: Sendable, Equatable {
    public struct Day: Sendable, Equatable {
        /// The day's first moment.
        public var start: Date
        public var seconds: Double
    }

    public var clips = 0
    public var bytes = 0
    /// Recorded time, all recordings.
    public var seconds: Double = 0
    /// Of that, time away (nobody there, or locked), where it has been measured.
    public var awaySeconds: Double = 0
    public var todaySeconds: Double = 0
    /// Today and the six days before it.
    public var weekSeconds: Double = 0
    /// The last `dayCount` days, oldest first, today last.
    public var days: [Day] = []
    /// Recorded time by hour of the day, midnight first: 24 values, all days together.
    public var hours = [Double](repeating: 0, count: 24)
    /// Days in a row with a recording, ending today, or yesterday when today has none yet.
    public var streak = 0
    /// Days with any recording.
    public var activeDays = 0
    public var longestSeconds: Double = 0
    /// Recordings that have a length.
    public var sessions = 0
    public var first: Date?

    public static let dayCount = 14

    public var averageSeconds: Double { sessions > 0 ? seconds / Double(sessions) : 0 }
    /// Recorded time with someone there.
    public var presentSeconds: Double { max(0, seconds - awaySeconds) }
    /// The hour of the day with the most recorded time, nil when nothing was recorded.
    public var busiestHour: Int? {
        guard let most = hours.max(), most > 0 else { return nil }
        return hours.firstIndex(of: most)
    }

    public init(recordings: [Recording], now: Date = Date(), calendar: Calendar = .current) {
        clips = recordings.count
        bytes = recordings.reduce(0) { $0 + $1.bytes }
        first = recordings.compactMap(\.created).min()
        var perDay: [Date: Double] = [:]
        for recording in recordings {
            guard !recording.isInProgress, let summary = recording.summary, let created = recording.created,
                  summary.seconds.isFinite, summary.seconds > 0
            else { continue }
            sessions += 1
            seconds += summary.seconds
            longestSeconds = max(longestSeconds, summary.seconds)
            awaySeconds += min(summary.seconds, Double(recording.away?.skippedFrames ?? 0))
            // Hour by hour, so a recording across midnight counts on both days.
            var cursor = created
            let end = created.addingTimeInterval(summary.seconds)
            while cursor < end {
                let hour = calendar.dateInterval(of: .hour, for: cursor)
                let next = min(end, hour?.end ?? end)
                guard next > cursor else { break }
                let piece = next.timeIntervalSince(cursor)
                hours[calendar.component(.hour, from: cursor)] += piece
                perDay[calendar.startOfDay(for: cursor), default: 0] += piece
                cursor = next
            }
        }
        activeDays = perDay.count
        let today = calendar.startOfDay(for: now)
        func day(_ back: Int) -> Date { calendar.date(byAdding: .day, value: -back, to: today) ?? today }
        days = (0..<Self.dayCount).reversed().map { Day(start: day($0), seconds: perDay[day($0)] ?? 0) }
        todaySeconds = perDay[today] ?? 0
        weekSeconds = (0..<7).reduce(0) { $0 + (perDay[day($1)] ?? 0) }
        var back = perDay[today] == nil ? 1 : 0
        while perDay[day(back)] != nil, back < 10_000 {
            streak += 1
            back += 1
        }
    }

    /// Per-app time across recordings, most first: the sums of each recording's `SessionContext`.
    public static func apps(in contexts: [SessionContext]) -> [SessionContext.App] {
        var totals: [String: SessionContext.App] = [:]
        for app in contexts.flatMap(\.apps) {
            let key = app.bundleID ?? app.name
            totals[key, default: SessionContext.App(name: app.name, bundleID: app.bundleID, seconds: 0)].seconds += app.seconds
        }
        return totals.values.sorted { ($1.seconds, $0.name) < ($0.seconds, $1.name) }
    }

    /// "12 h 34 min", "47 min", "0 min": a total, to the minute.
    public static func duration(_ seconds: Double) -> String {
        let minutes = Int((max(0, seconds.isFinite ? seconds : 0) / 60).rounded())
        let (hours, rest) = (minutes / 60, minutes % 60)
        if hours > 0 { return rest > 0 ? "\(hours) h \(rest) min" : "\(hours) h" }
        return "\(rest) min"
    }
}
