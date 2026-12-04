import Foundation
import Testing
@testable import OneHertzCore

/// The overview's numbers, from recordings' starts and lengths.
@Suite struct UsageStatsTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }

    private func recording(_ day: Int, _ hour: Int, _ minute: Int = 0, seconds: Double?, bytes: Int = 100,
                           live: Bool = false, away: Int = 0) -> Recording {
        Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(day)-\(hour)-\(minute)")),
            summary: seconds.map { ScreenRecorder.Summary(frames: Int($0), repeatedFrames: 0, droppedFrames: 0, seconds: $0, bytes: bytes) },
            bytes: bytes, isInProgress: live, playable: [], created: date(day, hour, minute),
            away: away > 0 ? TimeAway(spans: [0..<away]) : nil)
    }

    @Test func totalsDaysAndStreakAddUp() {
        let stats = UsageStats(recordings: [
            recording(10, 9, seconds: 3600, away: 600),
            recording(10, 14, seconds: 1800),
            recording(9, 9, 30, seconds: 1200),
            recording(8, 20, seconds: 600),
            recording(5, 9, seconds: 7200),
            recording(10, 16, seconds: nil, bytes: 7),          // never closed, unreadable
            recording(10, 17, seconds: nil, bytes: 3, live: true),
        ], now: date(10, 18), calendar: calendar)

        #expect(stats.clips == 7)
        #expect(stats.sessions == 5)
        #expect(stats.bytes == 510)
        #expect(stats.seconds == 14_400)
        #expect(stats.awaySeconds == 600 && stats.presentSeconds == 13_800)
        #expect(stats.todaySeconds == 5400)
        #expect(stats.weekSeconds == 14_400)
        #expect(stats.longestSeconds == 7200 && stats.averageSeconds == 2880)
        #expect(stats.activeDays == 4)
        // The 10th, 9th and 8th; the 7th has nothing.
        #expect(stats.streak == 3)
        #expect(stats.days.count == UsageStats.dayCount)
        #expect(stats.days.last == UsageStats.Day(start: date(10, 0), seconds: 5400))
        #expect(stats.days.map(\.seconds).reduce(0, +) == 14_400)
        #expect(stats.first == date(5, 9))
        // 9 o'clock: an hour on the 10th, twenty minutes on the 9th, an hour on the 5th.
        #expect(stats.hours[9] == 3600 + 1200 + 3600)
        #expect(stats.busiestHour == 9)
    }

    @Test func aRecordingAcrossMidnightCountsOnBothDaysAndHours() {
        let stats = UsageStats(recordings: [recording(9, 23, 30, seconds: 3600)], now: date(10, 12), calendar: calendar)
        #expect(stats.days.last?.seconds == 1800)
        #expect(stats.days.dropLast().last?.seconds == 1800)
        #expect(stats.hours[23] == 1800 && stats.hours[0] == 1800)
        #expect(stats.todaySeconds == 1800 && stats.activeDays == 2)
    }

    @Test func aStreakSurvivesUntilTodayHasARecordingAndEndsAfterAMissedDay() {
        let yesterday = [recording(9, 9, seconds: 60), recording(8, 9, seconds: 60)]
        #expect(UsageStats(recordings: yesterday, now: date(10, 8), calendar: calendar).streak == 2)
        #expect(UsageStats(recordings: yesterday, now: date(11, 8), calendar: calendar).streak == 0)
    }

    @Test func anEmptyLibraryIsAllZeros() {
        let stats = UsageStats(recordings: [], now: date(10, 8), calendar: calendar)
        #expect(stats.clips == 0 && stats.seconds == 0 && stats.streak == 0 && stats.averageSeconds == 0)
        #expect(stats.busiestHour == nil && stats.first == nil)
        #expect(stats.days.count == UsageStats.dayCount)
    }

    @Test func appsAddUpAcrossRecordingsMostFirst() {
        let a = SessionContext(apps: [.init(name: "Figma", bundleID: "com.figma.Desktop", seconds: 100), .init(name: "Xcode", bundleID: "x", seconds: 40)], windows: [], seconds: 140)
        let b = SessionContext(apps: [.init(name: "Xcode", bundleID: "x", seconds: 90), .init(name: "Safari", bundleID: "s", seconds: 5)], windows: [], seconds: 95)
        let apps = UsageStats.apps(in: [a, b])
        #expect(apps.map(\.name) == ["Xcode", "Figma", "Safari"])
        #expect(apps.map(\.seconds) == [130, 100, 5])
    }

    @Test func durationsReadToTheMinute() {
        #expect(UsageStats.duration(0) == "0 min")
        #expect(UsageStats.duration(1316) == "22 min")
        #expect(UsageStats.duration(3600) == "1 h")
        #expect(UsageStats.duration(45_240) == "12 h 34 min")
        #expect(UsageStats.duration(.nan) == "0 min")
    }
}
