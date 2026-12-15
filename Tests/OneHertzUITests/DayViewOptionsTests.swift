import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// The window's View menu (short clips folded into a line after the cards, earlier days
/// collapsed, the timeline) and what each costs. Made-up recordings; no file is opened.
@MainActor
@Suite struct DayViewOptionsTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private static let now = SessionPlacement.date(named: "2026-12-10_12-00-00", calendar: calendar)!

    private func recording(_ name: String, seconds: Double) -> Recording {
        Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")),
            summary: ScreenRecorder.Summary(frames: Int(seconds), repeatedFrames: 0, droppedFrames: 0, seconds: seconds, bytes: 1000),
            bytes: 1000, isInProgress: false, playable: [], created: SessionPlacement.date(named: name, calendar: Self.calendar))
    }

    /// Today: one long clip and three short ones (one minute in all); yesterday: one long clip.
    private var list: [Recording] {
        [
            recording("2026-12-10_09-00-00", seconds: 600), recording("2026-12-10_10-00-00", seconds: 20),
            recording("2026-12-10_10-10-00", seconds: 20), recording("2026-12-10_10-20-00", seconds: 20),
            recording("2026-12-09_08-00-00", seconds: 900),
        ]
    }

    private func panel(
        _ settings: MenuSettings = MenuSettings(), cache: WorkspaceDerivedCache = WorkspaceDerivedCache()
    ) -> WorkspacePanel {
        var initial = WorkspacePanel.Initial()
        initial.width = 1400
        let panel = WorkspacePanel(
            capture: CaptureState(phase: .ready), recordings: list, update: nil, settings: settings, initial: initial, cache: cache,
            now: Self.now, calendar: Self.calendar)
        return panel
    }

    private func clips(_ lines: [String]) -> [String] { lines.filter { $0.hasPrefix("clip: ") } }

    // MARK: The list

    /// The table has a row for every clip, so a folded clip is selected there like any
    /// other: the inspector once stayed at "No Clip Selected" for every clip under a minute.
    @Test func aClipUnderAMinuteSelectedInTheListReachesTheInspector() {
        let short = list[1], other = list[2], long = list[0]
        var one = WorkspaceSelection()
        one.select(short)
        var settings = MenuSettings()
        settings.layout = .list
        let table = panel(settings)
        #expect(table.derived(query: "", unfolded: [], selection: one).selected?.recording.id == short.id)
        #expect(table.derived(query: "", unfolded: [], selection: one).visibleIDs.count == list.count)
        var several = one
        several.click(other, .toggle, in: [])
        several.click(long, .toggle, in: [])
        #expect(table.derived(query: "", unfolded: [], selection: several).several != nil)
        // The grid still holds the selection to what it shows: a folded clip is not there.
        #expect(panel().derived(query: "", unfolded: [], selection: one).selected == nil)
        // One cache across a layout change: the list's answer is not the grid's.
        let cache = WorkspaceDerivedCache()
        #expect(panel(cache: cache).derived(query: "", unfolded: [], selection: one).selected == nil)
        #expect(panel(settings, cache: cache).derived(query: "", unfolded: [], selection: one).selected?.recording.id == short.id)
    }

    // MARK: Days

    @Test func everyDayStartsOpenAndTheOptionCollapsesAllButTheFirst() {
        let open = panel().labels
        #expect(open.filter { $0.hasPrefix("day: ") && $0.hasSuffix("[open]") }.count == 2)
        #expect(!open.contains { $0.hasSuffix("[closed]") })
        #expect(open.contains { $0.hasPrefix("menu: View (Fold Clips Under a Minute [on], Collapse Earlier Days, Timeline [on])") })
        var settings = MenuSettings()
        settings.collapsesEarlierDays = true
        let collapsed = panel(settings).labels
        #expect(collapsed.contains { $0.hasPrefix("day: Today") && $0.hasSuffix("[open]") })
        #expect(collapsed.contains { $0.hasPrefix("day: Yesterday") && $0.hasSuffix("[closed]") })
        #expect(collapsed.contains { $0.hasPrefix("menu: View (") && $0.contains("Collapse Earlier Days [on]") })
    }

    @Test func theViewMenuIsOnlyInTheGrid() {
        var settings = MenuSettings()
        settings.layout = .list
        #expect(!panel(settings).labels.contains { $0.hasPrefix("menu: View") })
        #expect(!WorkspaceClipsPane.labels(sections: [], isLibraryEmpty: false, query: "x", layout: .list, notice: nil).contains { $0.hasPrefix("menu: View") })
    }

    @Test func noTimelineWhenTheOptionIsOff() {
        var settings = MenuSettings()
        settings.showsDayTimeline = false
        let labels = panel(settings).labels
        #expect(!labels.contains { $0.contains("timeline: ") })
        #expect(labels.contains { $0.hasPrefix("menu: View (") && $0.hasSuffix(", Timeline)") })
    }

    // MARK: Short clips

    @Test func shortClipsAreALineAfterTheCardsNotABarAtTheHead() {
        let lines = panel().labels
        let day = lines.firstIndex { $0.hasPrefix("day: Today") }!
        let line = lines.firstIndex { $0.hasPrefix("short clips: ") }!
        let cards = lines.indices.filter { lines[$0].hasPrefix("clip: ") }
        #expect(clips(lines).count == 2)   // yesterday's and today's long ones; the three short are folded
        #expect(line > day && lines[line].hasPrefix("short clips: 3 clips under a minute · 1 min · Show ("))
        #expect(!lines.contains { $0.hasPrefix("folded: ") })
        // After today's card and before the next day.
        let next = lines.firstIndex { $0.hasPrefix("day: Yesterday") }!
        #expect(cards.first! < line && line < next)
    }

    @Test func pressedTheDayShowsEveryClipInTimeOrderAndTheLineSaysHide() {
        let today = Self.calendar.startOfDay(for: Self.now)
        // The pane's labels take the unfolded days as a value.
        let sections = panel().sections
        let labels = WorkspaceClipsPane.labels(
            sections: sections, isLibraryEmpty: false, query: "", layout: .grid, notice: nil, now: Self.now, calendar: Self.calendar,
            unfolded: [today])
        #expect(clips(labels).count == 5)
        let line = labels.firstIndex { $0.hasPrefix("short clips: ") }!
        #expect(labels[line].hasPrefix("short clips: 3 clips under a minute · 1 min · Hide ("))
        #expect(labels[line].contains("VoiceOver: Hide 3 clips under a minute · 1 min"))
        // Today's four cards (time order, the long one first among them) come before the line, which comes before yesterday.
        let cards = labels.indices.filter { labels[$0].hasPrefix("clip: ") && $0 < line }
        #expect(cards.count == 4 && line < labels.firstIndex { $0.hasPrefix("day: Yesterday") }!)
        let section = sections[0]
        #expect(section.shortLine(unfolded: false) == "3 clips under a minute · 1 min · Show")
        #expect(section.shortLine(unfolded: true) == "3 clips under a minute · 1 min · Hide")
        #expect(section.shortLineAccessibility(unfolded: false) == "Show 3 clips under a minute · 1 min")
    }

    @Test func withTheOptionOffNothingFoldsAndThereIsNoLine() {
        var settings = MenuSettings()
        settings.foldsShortClips = false
        let panel = panel(settings)
        #expect(panel.sections.allSatisfy { $0.folded.isEmpty })
        let lines = panel.labels
        #expect(clips(lines).count == 5)
        #expect(!lines.contains { $0.hasPrefix("short clips: ") || $0.hasPrefix("folded: ") })
        #expect(lines.contains { $0.hasPrefix("menu: View (Fold Clips Under a Minute,") })
        // The menu-bar panel's sections are not affected by the option's default.
        #expect(!self.panel().sections[0].folded.isEmpty)
    }

    // MARK: Costs

    @Test func theFoldOptionIsOnePassAndTheOtherTwoRunNone() {
        let cache = WorkspaceDerivedCache()
        _ = panel(cache: cache).body
        #expect(cache.derives == 1)
        var collapse = MenuSettings()
        collapse.collapsesEarlierDays = true
        _ = panel(collapse, cache: cache).derived()
        var noTimeline = MenuSettings()
        noTimeline.showsDayTimeline = false
        _ = panel(noTimeline, cache: cache).derived()
        #expect(cache.derives == 1)
        var noFold = MenuSettings()
        noFold.foldsShortClips = false
        let derived = panel(noFold, cache: cache)
        _ = derived.derived()
        _ = derived.derived()
        #expect(cache.derives == 2)
        // The unfolded days and the selection still cost what they did.
        var selection = WorkspaceSelection(nil)
        selection.select(list[0])
        _ = derived.derived(query: "", unfolded: [], selection: selection)
        #expect(cache.derives == 2)
    }

    @Test func theViewMenuSaysWhyItsOptionsDoNothingInAListWithoutDays() {
        #expect(WorkspaceClipsPane.hasDays(.newest) && WorkspaceClipsPane.hasDays(.oldest))
        for sort in [ClipSort.longest, .largest, .shortest, .smallest] {
            #expect(!WorkspaceClipsPane.hasDays(sort))
            let lines = WorkspaceClipsPane.labels(
                sections: [], isLibraryEmpty: false, query: "", layout: .grid, notice: nil, sort: sort)
            let menu = lines.first { $0.hasPrefix("menu: View") }
            #expect(menu?.contains("all disabled: Days show when sorted by date; button: Sort by Newest First") == true)
        }
        let dated = WorkspaceClipsPane.labels(sections: [], isLibraryEmpty: false, query: "", layout: .grid, notice: nil)
        #expect(dated.first { $0.hasPrefix("menu: View") }?.contains("disabled") == false)
    }
}
