import AppKit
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

    private func session(_ name: String, bytes: Int) -> SessionCopy {
        SessionCopy(
            url: URL(fileURLWithPath: "/made-up/Sessions/\(name).mp4"), bytes: bytes, record: nil,
            nameFacts: .init(first: "a", clips: 2, height: 1080, speed: 60), made: nil)
    }

    @Test func theLibraryPanelNamesItsRowsTheFootprintAndNothingAboutTheCapture() {
        let footprint = LibraryFootprint(recordings: [recording("a", hoursAgo: 1, seconds: 60)], sessions: [session("one", bytes: 120_000_000)])
        #expect(footprint.masters == 9 && footprint.madeVideos == 120_000_000 && footprint.total == 120_000_009)
        let lines = WorkspaceSidebar.labels(
            scope: .madeVideos, clipCount: 12, videoCount: 1, footprint: footprint, update: nil, settings: MenuSettings(),
            showsPreferences: false)
        #expect(lines.first == "heading: Library")
        #expect(lines.contains { $0.hasPrefix("  All Clips 12 ") })
        #expect(lines.contains { $0.hasPrefix("  [Made Videos] 1 ") })
        #expect(lines.contains { $0.hasPrefix("footprint: Library Footprint ") && $0.contains("made videos") && $0.contains("not counted") })
        #expect(lines.contains { $0.hasPrefix("footer: ") && $0.contains("Preferences") && $0.contains("Quit") })
        #expect(!lines.contains { $0.contains("Record") || $0.contains("display") || $0.contains("preview") })
        // No video made: the footprint is the masters alone and says so.
        #expect(LibraryFootprint(masters: 5, madeVideos: 0).breakdown == "Masters only")
        #expect(WorkspaceSidebar.count(.all, clips: 12, videos: 1) == 12 && WorkspaceSidebar.count(.madeVideos, clips: 12, videos: 1) == 1)
    }

    /// A section put away keeps its heading (and Projects its +) and lists no row.
    @Test func aSectionPutAwayKeepsItsHeadingAndListsNoRow() {
        let project = ProjectList.Project(id: "p", name: "Made-up project", colour: .green)
        func lines(_ settings: MenuSettings) -> [String] {
            WorkspaceSidebar.labels(
                scope: .favorites, clipCount: 12, videoCount: 1, footprint: LibraryFootprint(), update: nil, settings: settings,
                showsPreferences: false, projects: [project], projectCounts: ["p": 2])
        }
        let open = lines(MenuSettings())
        #expect(open.contains { $0.hasPrefix("  All Clips 12 ") && $0.contains("(⌘1)") })
        #expect(open.contains { $0.hasPrefix("  Made-up project 2 ") })
        let noLibrary = lines(MenuSettings(collapsesLibrary: true))
        #expect(noLibrary.first == "heading: Library (closed; help: Show Library)")
        #expect(!noLibrary.contains { $0.contains("All Clips") || $0.contains("Favorites") || $0.contains("Made Videos") })
        #expect(noLibrary.contains { $0.hasPrefix("  Made-up project 2 ") })
        let noProjects = lines(MenuSettings(collapsesProjects: true))
        #expect(noProjects.contains("heading: Projects (closed; help: Show Projects) (button: +, help: New Project…)"))
        #expect(!noProjects.contains { $0.contains("Made-up project") })
        #expect(noProjects.contains { $0.hasPrefix("  [Favorites] ") })
        #expect(WorkspaceSidebar.sectionHelp("Library", collapsed: false) == "Hide Library")
    }

    @Test func theSidebarShowsPreferencesInsteadWhenAsked() {
        let lines = WorkspaceSidebar.labels(
            scope: .all, clipCount: 0, videoCount: 0, footprint: LibraryFootprint(), update: nil, settings: MenuSettings(),
            showsPreferences: true)
        #expect(lines.first == "title: Preferences; button: Done")
        #expect(!lines.contains { $0.hasPrefix("heading") })
    }

    @Test func theMadeVideosListNamesEachVideoOrSaysThereAreNone() {
        let none = MadeVideosPane.labels(sessions: [], selected: nil, notice: nil)
        #expect(none == ["header: Made Videos", "empty: \(MadeVideosPane.emptyTitle) / \(MadeVideosPane.emptyText)"])
        let made = [session("one", bytes: 120_000_000), session("two", bytes: 80_000_000)]
        let lines = MadeVideosPane.labels(sessions: made, selected: made[1].id, notice: nil)
        #expect(lines.first == "header: Made Videos · 2 videos · \(Format.size(200_000_000))")
        #expect(lines.filter { $0.hasPrefix("session: ") }.count == 2)
        #expect(lines.filter { $0.hasSuffix("(selected)") }.count == 1)
        #expect(MadeVideosPane.summary([made[0]])?.hasPrefix("1 video · ") == true)
    }

    @Test func whileAppsAreBeingReadTheSidebarSaysSo() {
        let lines = OverviewDetails.sidebarLabels(stats: stats, apps: nil, calendar: calendar)
        #expect(lines.last == "  Apps in front: \(OverviewStrip.readingApps)")
        #expect(OverviewDetails.sidebarLabels(stats: stats, apps: [], calendar: calendar).last == "  Apps in front: \(OverviewStrip.noApps)")
    }

    /// A popover keeps the height it opened at, so while the apps are still being read it
    /// is as tall as with a full list of them: what arrives never needs more room.
    @Test func thePopoverIsAsTallWhileTheAppsAreReadAsWithAFullList() {
        func height(_ apps: [SessionContext.App]?) -> CGFloat {
            let popover = CaptureDetails(
                state: CaptureState(phase: .ready, display: display), stats: stats, apps: apps, calendar: calendar,
                setFilter: { _ in })
            return NSHostingView(rootView: popover).fittingSize.height
        }
        let full = (1...OverviewStrip.appCount).map { SessionContext.App(name: "App \($0)", seconds: 6000 / $0) }
        let reading = height(nil)
        #expect(reading >= height(full), "the list that arrives fits the height the popover opened at")
        #expect(reading - height(full) < 1, "and no room is held beyond a full list's")
        #expect(reading > height(Array(full.prefix(2))))
        #expect(reading <= CaptureDetails.maximumHeight)
    }

    /// The popover opens over a day's surface, the canvas and the list's rows, so its
    /// ground is a step off each of them, darker in the light appearance and lighter in
    /// the dark, and its tiles are a step off the ground. On the inspector's fill it was
    /// one level from a day's surface in light and darker than one in dark, and in light
    /// its white tiles were 6 levels off it: it got lost, most of all in light.
    @Test func thePopoversGroundStandsOffWhatItOpensOver() {
        for (name, isDark) in [(NSAppearance.Name.aqua, false), (.darkAqua, true)] {
            let ground = level(CaptureDetails.ground, in: name)
            for (behind, what) in [(Palette.strip, "a day's surface"), (Palette.canvas, "the canvas")] {
                let step = ground - level(behind, in: name)
                #expect(isDark ? step >= 6 : step <= -5, "\(name.rawValue), \(what): \(step)")
            }
            let tile = level(Palette.card, over: CaptureDetails.ground, in: name) - ground
            #expect(tile >= 9, "\(name.rawValue), a tile: \(tile)")
        }
    }

    /// A colour's level in an appearance: the mean of its sRGB red, green and blue, 0 to
    /// 255, laid over `ground` when it is see-through.
    private func level(_ colour: Color, over ground: Color? = nil, in name: NSAppearance.Name) -> Double {
        var mean = 0.0
        var alpha = 1.0
        NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
            guard let resolved = NSColor(colour).usingColorSpace(.sRGB) else { return }
            mean = Double(resolved.redComponent + resolved.greenComponent + resolved.blueComponent) / 3 * 255
            alpha = Double(resolved.alphaComponent)
        }
        guard let ground, alpha < 1 else { return mean }
        return mean * alpha + level(ground, in: name) * (1 - alpha)
    }

    @Test func theCaptureControlsNameTheStateAndTheClock() {
        let ready = WorkspaceStrip.labels(state: CaptureState(phase: .ready, display: display), stats: stats, settings: MenuSettings())
        #expect(ready.first?.hasPrefix("button: Record (⌘R)") == true)
        #expect(ready.contains("display: Made-up Display"))
        #expect(ready.contains("today: 47m today"))
        #expect(!ready.contains { $0.hasPrefix("state:") || $0.hasPrefix("clock:") || $0.contains("preview") })
        #expect(ready.last?.contains("Stats & Display") == true)
        let recording = WorkspaceStrip.labels(
            state: CaptureState(phase: .recording, elapsed: 65, display: display), stats: stats, settings: MenuSettings())
        #expect(recording.first?.hasPrefix("button: Stop Capture (⌘R)") == true)
        #expect(recording.contains("state: Recording") && recording.contains("clock: 1:05"))
        // The live preview's home is the popover, while there is a recording.
        #expect(recording.contains { $0.contains("opens a popover: preview, display picker") })
        #expect(recording.contains { $0.hasPrefix("  popover preview: 1:05") })
    }

    @Test func theClockAndThePopoversPreviewReadTheLiveValuesAndTheStripDoesNot() {
        var reads = 0
        let live: @MainActor () -> LiveCapture = {
            reads += 1
            return LiveCapture(elapsed: 5, frames: 5, bytes: 1)
        }
        let state = CaptureState(phase: .recording)
        let strip = WorkspaceStrip(
            state: state, stats: stats, apps: nil, calendar: calendar, settings: MenuSettings(), actions: MenuActions(),
            live: live, showsDetails: .constant(true))
        _ = strip.body
        _ = strip.row(.init())
        #expect(reads == 0)
        _ = LiveClock(state: state, live: live).body
        #expect(reads == 1)
        _ = LivePreviewCard(state: state, preview: nil, live: live).body
        #expect(reads == 2)
        // The same numbers compare equal, so SwiftUI leaves the charts alone on a redraw.
        let first = OverviewDetails(stats: stats, apps: nil, calendar: calendar, style: .sidebar)
        #expect(first == OverviewDetails(stats: stats, apps: nil, calendar: calendar, style: .sidebar))
        #expect(first != OverviewDetails(stats: stats, apps: [], calendar: calendar, style: .sidebar))
    }

    /// macOS closes a popover as the mouse goes down on its own button, and the button acts
    /// as the mouse comes up. A button that only turned the value round then opened the
    /// popover again, so a click on "Stats & Display" could not close it.
    @Test func aClickOnStatsAndDisplayClosesItsPopoverAndLeavesItClosed() throws {
        let toggle = DetailsToggle()
        // Closed and left alone: a press opens it.
        var shows = toggle.pressed(isShown: false, now: 90)
        #expect(shows)
        // A real click on the button with the popover open: the mouse going down sends the
        // popover away through its own binding, and the press that follows opens nothing.
        toggle.popoverIsSet(false, wasShown: shows, now: 100)
        shows = false
        shows = toggle.pressed(isShown: shows, now: 100.12)
        #expect(!shows)
        // Only that one press: the next opens it, however soon.
        shows = toggle.pressed(isShown: shows, now: 100.3)
        #expect(shows)
        // A press with no mouse going down first (VoiceOver, a screen-control tool) finds
        // the popover open and closes it. The binding set after that, with nothing
        // showing, is no dismissal, and the next press opens it.
        shows = toggle.pressed(isShown: shows, now: 101)
        #expect(!shows)
        toggle.popoverIsSet(false, wasShown: shows, now: 101.2)
        shows = toggle.pressed(isShown: shows, now: 101.3)
        #expect(shows)
        // Sent away by a click somewhere else or by Escape, and the button pressed once
        // that has settled: it opens.
        toggle.popoverIsSet(false, wasShown: shows, now: 200)
        shows = false
        #expect(toggle.pressed(isShown: shows, now: 200 + DetailsToggle.settles))
        // The popover being shown through its binding is no dismissal either.
        toggle.popoverIsSet(true, wasShown: false, now: 300)
        #expect(!toggle.pressed(isShown: true, now: 300.1))
        #expect(toggle.pressed(isShown: false, now: 300.2))
        // A click takes far less than the time allowed for it.
        #expect(DetailsToggle.settles >= 0.3 && DetailsToggle.settles <= 1)

        // The strip's button goes by this and its popover's binding tells it; the plain
        // turn-round is gone.
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/OneHertzUI")
        let strip = try String(contentsOf: folder.appendingPathComponent("WorkspaceStrip.swift"), encoding: .utf8)
        #expect(!strip.contains("showsDetails." + "toggle()"))
        #expect(!strip.contains("isPresented: $showsDetails"))
        #expect(strip.contains("showsDetails = toggle.pressed(isShown: showsDetails)"))
        #expect(strip.contains("toggle.popoverIsSet(shows, wasShown: showsDetails)"))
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
        let strip = WorkspaceStrip.labels(state: paused, stats: stats, settings: MenuSettings())
        #expect(strip.contains { $0.hasPrefix("button: Stop Capture (⌘R)") })
        #expect(strip.contains { $0.hasPrefix("button: Resume;") } && strip.contains("state: Paused") && strip.contains("clock: 12:34"))
        #expect(strip.contains { $0.hasPrefix("  popover preview: Paused 12:34 |") && $0.contains("nothing is captured") })
        let panel = CapturePane.labels(state: paused, update: nil, settings: MenuSettings(), preview: false)
        #expect(panel.contains { $0.hasPrefix("button: Resume;") })
        let recording = WorkspaceStrip.labels(
            state: CaptureState(phase: .recording, display: display), stats: stats, settings: MenuSettings())
        #expect(recording.contains { $0.hasPrefix("button: Pause;") })
        #expect(MenuBarBadge.color(for: .paused) == .systemOrange)
    }
}
