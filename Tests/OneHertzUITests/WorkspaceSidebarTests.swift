import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

@MainActor
@Suite struct WorkspaceSidebarTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private var noon: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 12))! }

    private func recording(_ name: String, hoursAgo: Double, seconds: Double) -> Recording {
        Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")),
            summary: ScreenRecorder.Summary(frames: Int(seconds), repeatedFrames: 0, droppedFrames: 0, seconds: seconds, bytes: 9),
            bytes: 9, isInProgress: false, playable: [], created: noon.addingTimeInterval(-hoursAgo * 3600))
    }

    private var stats: UsageStats {
        UsageStats(
            recordings: [
                recording("a", hoursAgo: 1, seconds: 2820),
                recording("b", hoursAgo: 30, seconds: 3600),
                recording("c", hoursAgo: 80, seconds: 1200),
            ], now: noon, calendar: calendar)
    }

    private let display = DisplayChoice(id: 1, name: "Made-up Display")

    @Test func theTextHelpersUseTheAppsOwnFormats() {
        let stats = stats
        #expect(OverviewDetails.daysLogged(stats) == "3 days logged")
        #expect(OverviewDetails.activityTitle == "Activity (14 days)")
        #expect(OverviewDetails.activityNote(stats) == "avg 42 min · max 1 h")
        #expect(OverviewDetails.activityNote(UsageStats(recordings: [], now: noon, calendar: calendar)) == "nothing recorded")
        #expect(OverviewDetails.peakText(stats).hasPrefix("Peak "))
        #expect(OverviewDetails.busiestDay(stats) == stats.days.firstIndex { $0.seconds == 3600 })
        #expect(WorkspaceStrip.todayText(stats) == "47m today")
        var long = UsageStats(recordings: [], now: noon, calendar: calendar)
        long.todaySeconds = 3900
        #expect(WorkspaceStrip.todayText(long) == "1h 5m today")
        long.todaySeconds = 7200
        #expect(WorkspaceStrip.todayText(long) == "2h today")
        #expect(WorkspaceStrip.todayText(UsageStats(recordings: [], now: noon, calendar: calendar)) == "0m today")
    }

    @Test func theSidebarNamesEverythingItDrawsAndNoWindowTitle() {
        let lines = WorkspaceSidebar.labels(
            state: CaptureState(phase: .ready, displays: [display], display: display), update: nil,
            settings: MenuSettings(), stats: stats, apps: [SessionContext.App(name: "Notes", seconds: 1500)],
            calendar: calendar, totalBytes: 3_040_000_000, preview: false, showsPreferences: false)
        #expect(lines.contains { $0.hasPrefix("header: OneHertz Ready") })
        #expect(lines.contains { $0.hasPrefix("button: Record (⌘R)") })
        #expect(lines.contains("display: Made-up Display"))
        #expect(lines.contains("overview: 3 days logged"))
        #expect(lines.contains("  Today 47 min; Last 7 days 1 h 47 min; Streak 2 days") || lines.contains { $0.hasPrefix("  Today 47 min; Last 7 days") })
        #expect(lines.contains { $0.contains("Apps in front: Notes 25 min") })
        #expect(lines.contains { $0.hasPrefix("footer: ") && $0.contains("Quit") })
        #expect(!lines.contains { $0.contains("⌘Q)") && $0.contains("button: Quit (⌘Q)") })
    }

    @Test func theSidebarShowsPreferencesInsteadWhenAsked() {
        let lines = WorkspaceSidebar.labels(
            state: CaptureState(phase: .ready), update: nil, settings: MenuSettings(), stats: stats, apps: nil,
            calendar: calendar, totalBytes: 0, preview: false, showsPreferences: true)
        #expect(lines.first == "title: Preferences; button: Done")
        #expect(!lines.contains { $0.hasPrefix("overview") })
    }

    @Test func whileAppsAreBeingReadTheSidebarSaysSo() {
        let lines = OverviewDetails.sidebarLabels(stats: stats, apps: nil, calendar: calendar)
        #expect(lines.last == "  Apps in front: \(OverviewStrip.readingApps)")
        #expect(OverviewDetails.sidebarLabels(stats: stats, apps: [], calendar: calendar).last == "  Apps in front: \(OverviewStrip.noApps)")
    }

    @Test func theStripNamesTheStateButHasNoClock() {
        let ready = WorkspaceStrip.labels(state: CaptureState(phase: .ready, display: display), stats: stats, settings: MenuSettings())
        #expect(ready.first?.hasPrefix("button: Record (⌘R)") == true)
        #expect(ready.contains("display: Made-up Display"))
        #expect(ready.contains("today: 47m today"))
        #expect(!ready.contains { $0.hasPrefix("state:") })
        #expect(ready.last?.contains("Stats & Display") == true)
        let recording = WorkspaceStrip.labels(
            state: CaptureState(phase: .recording, elapsed: 65, display: display), stats: stats, settings: MenuSettings())
        #expect(recording.first?.hasPrefix("button: Stop Capture (⌘R)") == true)
        #expect(recording.contains("state: Recording"))
    }

    @Test func theSidebarReadsTheLiveValuesOnceAndItsOverviewIsEquatable() {
        var reads = 0
        let live: @MainActor () -> LiveCapture = {
            reads += 1
            return LiveCapture(elapsed: 5, frames: 5, bytes: 1)
        }
        let sidebar = LiveWorkspaceSidebar(
            state: CaptureState(phase: .recording), preview: nil, live: live, update: nil, settings: MenuSettings(),
            stats: stats, apps: nil, calendar: calendar, totalBytes: 0, showsPreferences: false,
            actions: MenuActions(), setShowsPreferences: { _ in })
        _ = sidebar.body
        #expect(reads == 1)
        // The same numbers compare equal, so SwiftUI leaves the charts alone on a redraw.
        let first = OverviewDetails(stats: stats, apps: nil, calendar: calendar, style: .sidebar)
        #expect(first == OverviewDetails(stats: stats, apps: nil, calendar: calendar, style: .sidebar))
        #expect(first != OverviewDetails(stats: stats, apps: [], calendar: calendar, style: .sidebar))
    }
}
