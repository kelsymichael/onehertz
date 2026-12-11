import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// A day's clips on the clock, a closed day's row, and which days are open.
@MainActor
@Suite struct DayTimelineTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// Midnight UTC of a made-up day.
    private let day = Date(timeIntervalSince1970: 1_800_000_000 - 1_800_000_000.truncatingRemainder(dividingBy: 86_400))

    private func clip(_ name: String, hour: Double, seconds: Double?, live: Bool = false, apps: [String] = []) -> Clip {
        let recording = Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")),
            summary: seconds.map { ScreenRecorder.Summary(frames: Int($0), repeatedFrames: 0, droppedFrames: 0, seconds: $0, bytes: 1) },
            bytes: 1, isInProgress: live, playable: [], created: day.addingTimeInterval(hour * 3600))
        return Clip(recording: recording, details: ClipDetails(context: apps.first.map { "\($0) · Window" }, apps: apps))
    }

    @Test func aDaysClipsSitOnTheUsualHoursByStartAndRecordedLength() {
        let clips = [clip("late", hour: 14, seconds: 7200, apps: ["Figma"]), clip("early", hour: 10, seconds: 1800)]
        let line = DayTimeline.make(clips, day: day, now: day.addingTimeInterval(3 * 86_400), calendar: calendar)
        #expect(line.firstHour == 6 && line.lastHour == 22 && line.now == nil)
        // In clock order whatever the list's order.
        #expect(line.blocks.map(\.id) == clips.reversed().map(\.recording.id))
        #expect(line.blocks[0].start == 0.25 && line.blocks[0].length == 0.5 / 16 && line.blocks[0].app == nil)
        #expect(line.blocks[1].start == 0.5 && line.blocks[1].length == 2.0 / 16 && line.blocks[1].app == "Figma")
        #expect(line.blocks[1].help.hasPrefix("Figma · Window · "))
        #expect(line.tickHours == [6, 9, 12, 15, 18, 21])
    }

    @Test func theTrackGrowsToAClipOutsideTheUsualHoursAndIsCutAtMidnight() {
        let clips = [clip("dawn", hour: 4.5, seconds: 600), clip("night", hour: 23, seconds: 3 * 3600)]
        let line = DayTimeline.make(clips, day: day, now: day.addingTimeInterval(3 * 86_400), calendar: calendar)
        #expect(line.firstHour == 4 && line.lastHour == 24)
        #expect(line.blocks[1].start + line.blocks[1].length == 1)
    }

    @Test func todayHasANowLineAndTheRecordingInProgressRunsUpToIt() {
        let now = day.addingTimeInterval(11 * 3600)
        let line = DayTimeline.make([clip("live", hour: 10, seconds: nil, live: true)], day: day, now: now, calendar: calendar)
        #expect(line.now == 5.0 / 16)
        #expect(line.blocks[0].isLive && line.blocks[0].start + line.blocks[0].length == line.now)
        // A clip with no length to read still has a place (the view gives it a least width).
        let open = DayTimeline.make([clip("open", hour: 10, seconds: nil)], day: day, now: now, calendar: calendar)
        #expect(open.blocks[0].length == 0 && DayTimeline.minimumBlockWidth >= 4)
    }

    @Test func aClosedDayPicturesItsLongestClipsInListOrderAndNamesTheAppsThatLed() {
        let clips = [
            clip("a", hour: 16, seconds: 20, apps: ["Finder"]), clip("b", hour: 15, seconds: 1800, apps: ["Figma", "Safari"]),
            clip("c", hour: 12, seconds: 600, apps: ["Claude"]), clip("d", hour: 10, seconds: 3600, apps: ["Figma"]),
            clip("e", hour: 9, seconds: 900, apps: ["Claude"]),
        ]
        let section = ClipSection.sections(clips, sort: .newest, now: day, calendar: calendar)[0]
        let summary = DaySummary.make(section)
        #expect(summary.pictured.map(\.recording.name) == ["b", "d", "e"] && summary.more == 2)
        // Each clip's time goes to the app that led it; two apps at most; names only.
        #expect(summary.apps.map(\.name) == ["Figma", "Claude"] && summary.apps.map(\.seconds) == [5400, 1500])
        #expect(summary.appsLine == "Figma 1 h 30 min · Claude 25 min")
        #expect(summary.warnings.isEmpty)
        #expect(summary.labels.contains("  apps: Figma 1 h 30 min · Claude 25 min"))
    }

    @Test func everyDayIsOpenUnlessEarlierDaysAreCollapsedAndAFilterOpensThemAll() {
        let other = day.addingTimeInterval(-86_400)
        // By default every day is open.
        #expect(DayRows.isOpen(day, index: 0, choices: [:], filtering: false))
        #expect(DayRows.isOpen(other, index: 1, choices: [:], filtering: false))
        // With the option, only the first is, and a filter opens them all.
        #expect(DayRows.isOpen(day, index: 0, choices: [:], filtering: false, collapsesEarlier: true))
        #expect(!DayRows.isOpen(other, index: 1, choices: [:], filtering: false, collapsesEarlier: true))
        #expect(DayRows.isOpen(other, index: 1, choices: [:], filtering: true, collapsesEarlier: true))
        // What the person chose holds, filter or not.
        #expect(DayRows.isOpen(other, index: 1, choices: [other: true], filtering: false, collapsesEarlier: true))
        #expect(!DayRows.isOpen(day, index: 0, choices: [day: false], filtering: true, collapsesEarlier: true))
        #expect(!DayRows.isOpen(other, index: 1, choices: [other: false], filtering: false))

        let clips = [clip("today", hour: 10, seconds: 600), clip("before", hour: -14, seconds: 600)]
        let sections = ClipSection.sections(clips, sort: .newest, now: day, calendar: calendar)
        let open = WorkspaceClipsPane.labels(
            sections: sections, isLibraryEmpty: false, query: "", layout: .grid, notice: nil, now: day, calendar: calendar)
        #expect(open.filter { $0.hasSuffix("[open]") }.count == 2 && !open.contains { $0.hasSuffix("[closed]") })
        #expect(open.filter { $0.hasPrefix("clip: ") }.count == 2)
        #expect(!open.contains { $0.hasPrefix("button: Expand") || $0.hasPrefix("button: Collapse") })
        let labels = WorkspaceClipsPane.labels(
            sections: sections, isLibraryEmpty: false, query: "", layout: .grid, notice: nil, now: day, calendar: calendar,
            collapsesEarlier: true)
        #expect(labels.contains { $0.hasSuffix("[open]") } && labels.contains { $0.hasSuffix("[closed]") })
        #expect(labels.filter { $0.hasPrefix("clip: ") }.count == 1)
        #expect(labels.contains { $0.contains("timeline: ") } && labels.contains { $0.contains(DayRow.rhythmTitle) })
        // The list is a plain table: every clip a row, no days, no track, open or closed.
        let list = WorkspaceClipsPane.labels(
            sections: sections, isLibraryEmpty: false, query: "", layout: .list, notice: nil, now: day, calendar: calendar)
        #expect(list.filter { $0.hasPrefix("row: ") }.count == 2)
        #expect(!list.contains { $0.hasSuffix("[closed]") || $0.hasSuffix("[open]") || $0.contains("pictures: ") })
        #expect(!list.contains { $0.contains("timeline: ") || $0.contains(DayRow.rhythmTitle) })
    }

    @Test func theCollapseOptionLetsGoOfTheDaysThePersonOpenedOrClosed() {
        let other = day.addingTimeInterval(-86_400)
        var choices: [Date: Bool] = [other: true, day: false]
        var kept: Bool?
        DayRows.applyCollapse(true, choices: &choices) { kept = $0 }
        #expect(choices.isEmpty && kept == true)
        #expect(!DayRows.isOpen(other, index: 1, choices: choices, filtering: false, collapsesEarlier: true))
        #expect(DayRows.isOpen(day, index: 0, choices: choices, filtering: false, collapsesEarlier: true))
    }

    @Test func theTimelineOptionHidesTheTrackOfOpenDaysOnly() {
        let clips = [clip("today", hour: 10, seconds: 600), clip("before", hour: -14, seconds: 600)]
        let sections = ClipSection.sections(clips, sort: .newest, now: day, calendar: calendar)
        let on = WorkspaceClipsPane.labels(
            sections: sections, isLibraryEmpty: false, query: "", layout: .grid, notice: nil, now: day, calendar: calendar)
        #expect(on.filter { $0.contains("timeline: ") }.count == 2)
        let off = WorkspaceClipsPane.labels(
            sections: sections, isLibraryEmpty: false, query: "", layout: .grid, notice: nil, now: day, calendar: calendar,
            collapsesEarlier: true, showsTimeline: false)
        #expect(!off.contains { $0.contains("timeline: ") })
        // A closed day's row keeps its small rhythm track.
        #expect(off.contains { $0.contains(DayRow.rhythmTitle) })
        #expect(off.contains { $0.hasPrefix("menu: View (") && $0.hasSuffix(", Timeline)") })
    }

    @Test func anAppKeepsItsColourFromLaunchToLaunch() {
        #expect(AppTint.index("Figma") == AppTint.index("Figma"))
        #expect((0..<AppTint.colors.count).contains(AppTint.index("")))
        // Not Swift's own hash, which changes every launch: a fixed sum of the name.
        #expect(AppTint.index("a") == Int((UInt32(5381) &* 33 &+ 97) % UInt32(AppTint.colors.count)))
    }

    @Test func thePointerOnOneClipLetsGoOnlyOfItsOwnMark() {
        let link = HoverLink()
        link.pointer(over: "a", true)
        link.pointer(over: "b", true)
        link.pointer(over: "a", false)
        #expect(link.id == "b")
        link.pointer(over: "b", false)
        #expect(link.id == nil)
    }
}
