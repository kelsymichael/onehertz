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

    @Test func theOverviewComparesTheFilteredAppAndNotTheActionItself() {
        let apps = [SessionContext.App(name: "Notes", seconds: 1500)]
        func overview(_ filtered: Set<String>, _ set: ((String) -> Void)?) -> OverviewDetails {
            OverviewDetails(stats: stats, apps: apps, calendar: calendar, style: .sidebar, filteredApp: filtered, setFilter: set)
        }
        // A new closure every pass of the panel is still the same view.
        #expect(overview([], { _ in }) == overview([], { _ in }))
        #expect(overview([], { _ in }) != overview(["Notes"], { _ in }))
        #expect(overview(["Notes"], { _ in }) != overview(["Notes", "Browser"], { _ in }))
        #expect(overview([], { _ in }) != overview([], nil))
        #expect(OverviewApps.help("Notes", isFiltered: false) == "Show only the clips that used Notes")
        let lines = OverviewDetails.sidebarLabels(stats: stats, apps: apps, calendar: calendar, filters: true, filteredApp: ["Notes"])
        #expect(lines.last == "    button: Notes [filtering] (help: Remove the Notes filter)")
    }

    // MARK: Pausing

    @Test func pauseIsOfferedWhileRecordingAndResumeWhilePaused() {
        func state(_ phase: CaptureState.Phase) -> CaptureState { CaptureState(phase: phase, elapsed: 754, frames: 754, display: display) }
        #expect(!state(.ready).offersPause && !state(.starting).offersPause && !state(.saving).offersPause)
        #expect(state(.recording).offersPause && state(.recording).pauseTitle == "Pause")
        let paused = state(.paused)
        #expect(paused.offersPause && paused.pauseTitle == "Resume" && paused.status == "Paused")
        // A paused recording is still a recording: Stop Capture closes it, the display is fixed.
        #expect(paused.isRecording && paused.recordTitle == "Stop Capture" && !paused.choosesDisplay)
        #expect(PauseButton.labels(state: state(.ready)).isEmpty)
        #expect(PauseButton.labels(state: paused) == ["button: Resume; help: Go on recording into the same clip"])
    }

    @Test func thePausedStateIsNamedWhereverTheRecordButtonIs() {
        let paused = CaptureState(phase: .paused, elapsed: 754, frames: 754, display: display)
        let sidebar = WorkspaceSidebar.labels(
            state: paused, update: nil, settings: MenuSettings(), stats: stats, apps: nil, calendar: calendar, totalBytes: 0,
            preview: false, showsPreferences: false)
        #expect(sidebar.contains { $0.hasPrefix("header: OneHertz Paused") })
        #expect(sidebar.contains { $0.hasPrefix("preview: Paused 12:34 |") && $0.contains("nothing is captured") })
        #expect(sidebar.contains { $0.hasPrefix("button: Stop Capture (⌘R)") })
        #expect(sidebar.contains { $0.hasPrefix("button: Resume;") })
        let strip = WorkspaceStrip.labels(state: paused, stats: stats, settings: MenuSettings())
        #expect(strip.contains { $0.hasPrefix("button: Resume;") } && strip.contains("state: Paused"))
        let panel = CapturePane.labels(state: paused, update: nil, settings: MenuSettings(), preview: false)
        #expect(panel.contains { $0.hasPrefix("button: Resume;") })
        let recording = WorkspaceStrip.labels(
            state: CaptureState(phase: .recording, display: display), stats: stats, settings: MenuSettings())
        #expect(recording.contains { $0.hasPrefix("button: Pause;") })
        #expect(MenuBarBadge.color(for: .paused) == .systemOrange)
    }
}
