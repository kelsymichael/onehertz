import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// The list layout as a table: every clip a row, headings that sort, columns that drop with
/// width. All recordings are made up.
@MainActor
@Suite struct WorkspaceClipTableTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private static let now = start.addingTimeInterval(3 * 3600)

    private func recording(
        _ name: String, seconds: Double? = 600, bytes: Int = 1000, live: Bool = false, hoursAgo: Double = 0,
        playable: Set<RecordingLibrary.Copy.Kind> = []
    ) -> Recording {
        let summary = seconds.map {
            ScreenRecorder.Summary(frames: Int($0), repeatedFrames: 0, droppedFrames: 0, seconds: $0, bytes: 1000)
        }
        return Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")), summary: summary, bytes: bytes,
            isInProgress: live, playable: playable, created: Self.start.addingTimeInterval(-hoursAgo * 3600))
    }

    private func clips(_ recordings: [Recording], sort: ClipSort = .newest) -> [Clip] {
        Clip.list(recordings, sort: sort, details: { ClipDetails(context: "App · \($0.name)") }, exporting: { _ in nil },
                  primary: .standard, livePicture: nil)
    }

    private func labels(_ clips: [Clip], sort: ClipSort = .newest, width: CGFloat = 1000, selected: Set<Recording.ID> = []) -> [String] {
        let sections = ClipSection.sections(clips, sort: sort, now: Self.now, calendar: Self.calendar)
        return WorkspaceClipsPane.labels(
            sections: sections, isLibraryEmpty: false, query: "", layout: .list, notice: nil, selected: selected,
            now: Self.now, calendar: Self.calendar, sort: sort, tableWidth: width)
    }

    @Test func everyFilteredClipIsARowAndNothingIsFolded() {
        // Three brief clips on one day would fold in the grid; here they are rows like the rest.
        let all = clips([
            recording("long", seconds: 1800), recording("brief-a", seconds: 5), recording("brief-b", seconds: 9),
            recording("brief-c", seconds: 12), recording("yesterday", seconds: 300, hoursAgo: 24),
        ])
        let sections = ClipSection.sections(all, sort: .newest, now: Self.now, calendar: Self.calendar)
        #expect(sections.contains { $0.folded.count == 3 })
        let lines = labels(all)
        #expect(lines.filter { $0.hasPrefix("row: ") }.count == 5)
        #expect(!lines.contains { $0.hasPrefix("day: ") || $0.hasPrefix("folded: ") || $0.contains("under a minute") })
        #expect(!lines.contains { $0.contains("One Video") || $0.hasPrefix("button: ") })
        #expect(lines.contains("layout: list"))
    }

    @Test func aSelectedRowIsMarkedAndAWarningStaysBesideTheTitle() {
        let open = clips([recording("open", seconds: nil), recording("fine")])
        let lines = labels(open, selected: [open[0].recording.id])
        #expect(lines.filter { $0.contains("[selected]") }.count == 1)
        #expect(lines.contains { $0.hasPrefix("row: ") && $0.contains("[not closed]") })
    }

    @Test func aHeadingClickSortsByItsColumnAndASecondClickReverses() {
        #expect(ClipTable.sort(afterClicking: .date, current: .longest) == .newest)
        #expect(ClipTable.sort(afterClicking: .date, current: .newest) == .oldest)
        #expect(ClipTable.sort(afterClicking: .date, current: .oldest) == .newest)
        #expect(ClipTable.sort(afterClicking: .length, current: .newest) == .longest)
        #expect(ClipTable.sort(afterClicking: .length, current: .longest) == .shortest)
        #expect(ClipTable.sort(afterClicking: .size, current: .smallest) == .largest)
        #expect(ClipTable.sort(afterClicking: .size, current: .largest) == .smallest)
        #expect(ClipTable.sort(afterClicking: .title, current: .newest) == nil)
        #expect(ClipTable.sort(afterClicking: .copies, current: .newest) == nil)
        #expect(ClipTable.indicator(.date, sort: .newest) == true && ClipTable.indicator(.date, sort: .oldest) == false)
        #expect(ClipTable.indicator(.length, sort: .newest) == nil)
        let sorted = labels(clips([recording("a")]), sort: .shortest).first { $0.hasPrefix("headings: ") }
        #expect(sorted == "headings: Title | Date | [Length ▲] | Size | Copies")
        let byDate = labels(clips([recording("a")])).first { $0.hasPrefix("headings: ") }
        #expect(byDate == "headings: Title | [Date ▼] | Length | Size | Copies")
    }

    @Test func theNewSortsOrderTheClipsAndTheRecordingInProgressStaysFirst() {
        let list = [
            recording("big-long", seconds: 900, bytes: 900), recording("small-short", seconds: 30, bytes: 10),
            recording("live", seconds: nil, bytes: 5, live: true), recording("mid", seconds: 300, bytes: 300, hoursAgo: 5),
            recording("open", seconds: nil, bytes: 50, hoursAgo: 6),
        ]
        func names(_ sort: ClipSort) -> [String] { sort.sorted(list).map(\.name) }
        #expect(names(.shortest) == ["live", "open", "small-short", "mid", "big-long"])
        #expect(names(.smallest) == ["live", "small-short", "open", "mid", "big-long"])
        for sort in ClipSort.allCases { #expect(names(sort).first == "live") }
        let rows = labels(clips(list, sort: .oldest), sort: .oldest).filter { $0.hasPrefix("row: ") }
        #expect(rows.first?.contains("App · live") == true)
        #expect(ClipSort.allCases.map(\.rawValue).count == 6 && ClipSort(rawValue: "smallest") == .smallest)
        #expect(ClipSort.shortest.title == "Shortest First" && ClipSort.smallest.shortTitle == "Smallest")
    }

    @Test func columnsDropCopiesFirstThenSizeThenTheDateShortens() {
        let narrow = ClipTable.Fit.at(width: WorkspaceMetrics.centreMinimumWidth)
        #expect(narrow == ClipTable.Fit(showsCopies: false, showsSize: false, shortDate: true))
        #expect(narrow.columns == [.title, .date, .length])
        let mid = ClipTable.Fit.at(width: 600)
        #expect(mid.columns == [.title, .date, .length, .size] && !mid.shortDate)
        let wide = ClipTable.Fit.at(width: 900)
        #expect(wide.columns == [.title, .date, .length, .size, .copies] && !wide.shortDate)
        // Title and Length stay at every width, and the columns only ever come back in order.
        for width in stride(from: 440.0, through: 1200.0, by: 10.0) {
            let fit = ClipTable.Fit.at(width: width)
            #expect(fit.columns.contains(.title) && fit.columns.contains(.length))
            #expect(!fit.showsCopies || fit.showsSize)
            #expect(!fit.showsSize || !fit.shortDate)
        }
        let all = clips([recording("a", playable: [.share(speed: .x60, height: RecordingLibrary.Copy.Kind.standardHeight)])])
        let wideRow = labels(all, width: 900).first { $0.hasPrefix("row: ") }
        let narrowRow = labels(all, width: 440).first { $0.hasPrefix("row: ") }
        #expect(wideRow?.hasSuffix("[60×]") == true)
        #expect(narrowRow?.contains("[60×]") == false)
        #expect(narrowRow?.contains("KB") == false)
    }

    @Test func theDateReadsTodayYesterdayOrTheDay() {
        let time = Format.time(Self.start)
        let today = ClipTable.dateText(Self.start, short: false, now: Self.now, calendar: Self.calendar)
        #expect(today == "Today \(time)")
        let before = ClipTable.dateText(Self.start.addingTimeInterval(-24 * 3600), short: false, now: Self.now, calendar: Self.calendar)
        #expect(before == "Yesterday \(time)")
        let older = ClipTable.dateText(Self.start.addingTimeInterval(-5 * 24 * 3600), short: false, now: Self.now, calendar: Self.calendar)
        #expect(older.hasPrefix("May ") && older.contains(", ") && older.hasSuffix(time))
        #expect(ClipTable.dateText(Self.start, short: true, now: Self.now, calendar: Self.calendar) == "Today")
        #expect(ClipTable.dateText(nil, short: false, now: Self.now, calendar: Self.calendar) == "")
    }

    @Test func selectionHoverAndPlayingStateRunNoPassInTheListLayout() {
        let recordings = [recording("a"), recording("b"), recording("c")]
        let cache = WorkspaceDerivedCache()
        let panel = WorkspacePanel(
            capture: CaptureState(phase: .saving), recordings: recordings, details: { _ in ClipDetails(context: "Notes · Draft") },
            exporting: { _ in nil }, update: nil, settings: MenuSettings(layout: .list, sort: .longest), cache: cache, now: Self.start)
        _ = panel.body
        #expect(cache.derives == 1)
        var selection = WorkspaceSelection(nil)
        selection.select(recordings[1])
        _ = panel.derived(query: "", unfolded: [], selection: selection)
        selection.toggle(recordings[2])
        _ = panel.derived(query: "", unfolded: [], selection: selection)
        let focus = PlaybackFocus()
        focus.claim(.inspector)
        focus.claim(.card(recordings[0].id))
        _ = panel.body
        #expect(cache.derives == 1)
        #expect(cache.statsBuilds == 1)
        let rows = panel.labels.filter { $0.hasPrefix("row: ") }
        #expect(rows.count == 3 && panel.labels.contains("headings: Title | Date | [Length ▼] | Size | Copies"))
    }
}
