import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// The one-video button's words, when it opens a made video, and where a made video sits in
/// the list. Made-up recordings and sidecars; no file is opened.
@MainActor
@Suite struct SessionRowTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// 2026-12-10 12:00 UTC.
    private static let now = SessionPlacement.date(named: "2026-12-10_12-00-00", calendar: calendar)!

    private func recording(_ name: String) -> Recording {
        Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")),
            summary: ScreenRecorder.Summary(frames: 600, repeatedFrames: 0, droppedFrames: 0, seconds: 600, bytes: 1000),
            bytes: 1000, isInProgress: false, playable: [], created: SessionPlacement.date(named: name, calendar: Self.calendar))
    }

    private func copy(_ sources: [String], speed: Int = 60, made: String = "2026-12-10_11-00-00", withSidecar: Bool = true) -> SessionCopy {
        let facts = SessionCopy.NameFacts(first: sources[0], clips: sources.count, height: 1080, speed: speed)
        let name = RecordingLibrary.sessionName(first: sources[0], clips: sources.count, speed: .init(rawValue: speed)!, height: 1080)
        let date = SessionPlacement.date(named: made, calendar: Self.calendar)!
        let record = withSidecar
            ? SessionRecord(sources: sources, speed: speed, height: 1080, made: date, videoSeconds: 10, recordedSeconds: 600 * Double(sources.count))
            : nil
        return SessionCopy(url: URL(fileURLWithPath: "/made-up/Sessions/\(name)"), bytes: 100, record: record, nameFacts: facts, made: date)
    }

    private let names = ["2026-12-10_09-00-00", "2026-12-10_10-00-00", "2026-12-09_08-00-00"]

    private func sections(_ recordings: [Recording], sort: ClipSort = .newest) -> [ClipSection] {
        let clips = Clip.list(recordings, sort: sort, details: { _ in ClipDetails() }, exporting: { _ in nil }, primary: .standard, livePicture: nil)
        return ClipSection.sections(clips, sort: sort, now: Self.now, calendar: Self.calendar)
    }

    private var today: Date { Self.calendar.startOfDay(for: Self.now) }

    // MARK: The inspector of a made video

    @Test func aMadeVideosInspectorGivesBothTimesAndItsClipsInPlayOrder() {
        let listed = sections([recording(names[0]), recording(names[1])]).flatMap(\.clips)
        let made = copy([names[0], names[1], "2026-12-08_07-00-00"])
        let sources = SessionInspector.sources(of: made, clips: listed, now: Self.now, calendar: Self.calendar)
        #expect(sources.map(\.length) == ["10 min", "10 min", ""])
        #expect(sources[0].when.hasPrefix("Today "))
        // A recording that is not listed is named by the moment its folder name gives.
        #expect(sources[2].title.hasPrefix("Tue, Dec 8") && sources[2].when == "Not in the list")
        let labels = SessionInspector.labels(made, sources: sources)
        #expect(labels.contains("title: 3 clips · 60×"))
        // Recorded time and playing time, each named, the second with its speed.
        #expect(labels.contains("Recorded: 30 min") && labels.contains("Plays: 10 sec at 60×"))
        #expect(labels.contains("file: 1080p · \(Format.size(100))"))
        #expect(labels.contains { $0.hasPrefix("button: Play ") } && labels.contains { $0.hasPrefix("button: Show in Finder ") })

        // A file from before sidecars: what its name says, and a line saying why no more.
        let old = copy([names[0], names[1]], withSidecar: false)
        let oldLabels = SessionInspector.labels(old, sources: SessionInspector.sources(of: old, clips: listed, now: Self.now, calendar: Self.calendar))
        #expect(oldLabels.contains("title: 2 clips · 60×") && oldLabels.contains("note: \(SessionInspector.noRecordNote)"))
        #expect(!oldLabels.contains { $0.hasPrefix("Recorded") || $0.hasPrefix("Plays") || $0.hasPrefix("IN THIS VIDEO") })
        #expect(SessionRow.labels(made, selected: true)[0].hasSuffix("(selected)"))
    }

    // MARK: The heading's words

    @Test func theHeadingButtonSaysWhatYouGetAndStepsDown() {
        typealias B = SessionButton
        #expect(B.title(.full, count: 10, seconds: 60, opens: false) == "One Video · 10 clips → 1 min")
        #expect(B.title(.full, count: 9, seconds: 97.2, opens: false, speed: 60) == "One Video · 9 clips → 1 min 37 sec at 60×")
        #expect(B.title(.full, count: 5, seconds: 46.6, opens: false, speed: 60) == "One Video · 5 clips → 46.6 sec at 60×")
        #expect(B.title(.short, count: 10, seconds: 60, opens: false) == "One Video")
        #expect(B.title(.icon, count: 10, seconds: 60, opens: false) == nil)
        #expect(B.title(.full, count: 10, seconds: 60, opens: true) == "Open One Video")
        #expect(B.title(.short, count: 10, seconds: 60, opens: true) == "Open One Video")
        #expect(B.title(.icon, count: 10, seconds: 60, opens: true) == nil)
        // The estimate comes from recorded lengths at the current speed: 2 × 600 frames at 120×.
        let list = [recording(names[0]), recording(names[1])]
        #expect(SessionText.estimatedSeconds(list, speed: .x120) == 10)
        #expect(SessionText.headingHelp(count: 2, speed: .x120, existing: nil).contains("estimate"))
        #expect(SessionText.headingHelp(count: 2, speed: .x120, existing: nil).hasPrefix("Make one 120× video"))
    }

    @Test func theButtonOpensAVideoOnlyForTheSameClipsInTheSameOrderAtTheSameSpeed() {
        let list = [recording(names[0]), recording(names[1])]
        let made = copy([names[0], names[1]], speed: 120)
        #expect(SessionMatch.existing(for: list, speed: .x120, in: [made])?.url == made.url)
        #expect(SessionMatch.existing(for: list, speed: .x60, in: [made]) == nil)
        #expect(SessionMatch.existing(for: [list[1], list[0]], speed: .x120, in: [made]) == nil)
        #expect(SessionMatch.existing(for: [list[0], list[1], recording(names[2])], speed: .x120, in: [made]) == nil)
        #expect(SessionMatch.existing(for: [list[0]], speed: .x120, in: [made]) == nil)
        // A file with no sidecar does not say what is in it.
        #expect(SessionMatch.existing(for: list, speed: .x120, in: [copy([names[0], names[1]], speed: 120, withSidecar: false)]) == nil)

        func labels(_ sessions: [SessionCopy], several: Bool = false) -> [String] {
            WorkspacePanel(
                capture: CaptureState(phase: .ready), recordings: list, update: nil, settings: MenuSettings(playSpeed: .x120),
                initial: .init(selectedSeveral: several ? list.map(\.id) : []), sessions: sessions, now: Self.now, calendar: Self.calendar
            ).labels
        }
        #expect(labels([]).contains { $0.hasPrefix("  button: One Video · 2 clips → 10 sec at 120× (help: Make one 120× video of these 2 clips") })
        #expect(labels([made]).contains { $0.hasPrefix("  button: Open One Video (help: Open the one video already made of these 2 clips at 120×.") })
        #expect(labels([copy([names[0], names[1]], speed: 60)]).contains { $0.hasPrefix("  button: One Video · 2 clips") })
        // The same switch in the inspector (the bar stands in when it is hidden; same words).
        #expect(labels([], several: true).contains { $0.hasPrefix("button: Export as One Video") })
        #expect(labels([made], several: true).filter { $0.hasPrefix("button: Open One Video") }.count == 1)
        #expect(!labels([made], several: true).contains { $0.hasPrefix("button: Export as One Video") })
    }

    @Test func theSeveralClipsButtonOpensEvenWhileAnotherVideoIsBeingMade() {
        let several = SeveralClips(Clip.list(
            [recording(names[0]), recording(names[1])], sort: .newest, details: { _ in ClipDetails() }, exporting: { _ in nil },
            primary: .standard, livePicture: nil))
        let made = copy([names[0], names[1]])
        let busy = SessionExport(recordings: ["elsewhere"])
        #expect(several.isDisabled(session: busy))
        #expect(!several.isDisabled(session: busy, existing: made))
        #expect(several.buttonTitle(session: busy, existing: made) == SessionText.openTitle)
        #expect(several.existing(speed: .x60, in: [made])?.url == made.url)
    }

    // MARK: Where a session sits

    @Test func aSessionSitsAtTheHeadOfTheDayOfItsFirstRecordingNewestFirst() {
        let list = names.map(recording)
        let older = copy([names[0], names[1]], made: "2026-12-10_10-30-00")
        let newer = copy([names[0], names[1], names[2]], made: "2026-12-10_11-30-00")
        let early = copy([names[2], names[0]], made: "2026-12-10_11-45-00")
        let rows = SessionPlacement.rows(
            sessions: [early, newer, older], sections: sections(list), recordings: list, sort: .newest, filtering: false, calendar: Self.calendar)
        #expect(rows[today]?.map(\.url) == [newer.url, older.url])
        #expect(rows[Self.calendar.date(byAdding: .day, value: -1, to: today)!]?.map(\.url) == [early.url])
        // Oldest first has day headings too.
        let oldest = SessionPlacement.rows(
            sessions: [older], sections: sections(list, sort: .oldest), recordings: list, sort: .oldest, filtering: false, calendar: Self.calendar)
        #expect(oldest[today]?.count == 1)
    }

    @Test func aSessionIsHiddenInAFlatSort() {
        let list = names.map(recording)
        let made = copy([names[0], names[1]])
        for sort in [ClipSort.longest, .largest] {
            #expect(SessionPlacement.rows(
                sessions: [made], sections: sections(list, sort: sort), recordings: list, sort: sort, filtering: false, calendar: Self.calendar).isEmpty)
        }
    }

    @Test func aSessionWithoutASidecarSitsByItsFirstRecordingsNameAndOneWithGoneSourcesStillShows() {
        let list = names.map(recording)
        let old = copy([names[0], names[1]], withSidecar: false)
        // The first recording is gone from the library, but the day has other clips.
        let gone = copy(["2026-12-10_07-00-00", names[1]])
        let rows = SessionPlacement.rows(
            sessions: [old, gone], sections: sections(list), recordings: list, sort: .newest, filtering: false, calendar: Self.calendar)
        #expect(Set(rows[today]?.map(\.url) ?? []) == [old.url, gone.url])
        // A day the list does not have gets no row.
        let nowhere = copy(["2026-11-01_09-00-00", names[1]])
        #expect(SessionPlacement.rows(
            sessions: [nowhere], sections: sections(list), recordings: list, sort: .newest, filtering: false, calendar: Self.calendar).isEmpty)
    }

    @Test func withAFilterASessionShowsOnlyIfOneOfItsClipsIsListedUnderItsDay() {
        let list = names.map(recording)
        let made = copy([names[0], names[1]])
        let gone = copy(["2026-12-10_07-00-00", "2026-12-10_07-30-00"])
        // The filter keeps only the 10:00 clip of that day.
        let kept = sections(list.filter { $0.name == names[1] })
        let rows = SessionPlacement.rows(
            sessions: [made, gone], sections: kept, recordings: list, sort: .newest, filtering: true, calendar: Self.calendar)
        #expect(rows[today]?.map(\.url) == [made.url])
        // The filter keeps only the other day: the session's day has no section.
        let other = sections(list.filter { $0.name == names[2] })
        #expect(SessionPlacement.rows(
            sessions: [made], sections: other, recordings: list, sort: .newest, filtering: true, calendar: Self.calendar).isEmpty)
        // Not filtering: a session whose sources are all gone still shows.
        #expect(SessionPlacement.rows(
            sessions: [gone], sections: kept, recordings: list, sort: .newest, filtering: false, calendar: Self.calendar)[today]?.count == 1)
    }

    @Test func aSessionRowIsDrawnAtTheHeadOfItsDayInBothLayouts() {
        let list = names.map(recording)
        let made = copy([names[0], names[1]], speed: 120)
        for layout in ClipLayout.allCases {
            var settings = MenuSettings(playSpeed: .x120)
            settings.layout = layout
            let lines = WorkspacePanel(
                capture: CaptureState(phase: .ready), recordings: list, update: nil, settings: settings, sessions: [made],
                now: Self.now, calendar: Self.calendar).labels
            let day = lines.firstIndex { $0.hasPrefix("day: Today") }!
            let row = lines.firstIndex { $0.hasPrefix("  session: One video · 2 clips · 10 sec · 120×") }!
            let firstClip = lines.firstIndex { $0.hasPrefix("clip:") }!
            #expect(day < row && row < firstClip)
            #expect(lines.contains("    button: Play (help: Play this video)"))
            #expect(lines.contains("    button: Show in Finder (help: Show this video in Finder)"))
        }
    }

    @Test func aSessionRowGivesWhatIsKnownAndLeavesOutWhatIsNot() {
        #expect(SessionRow.detail(copy([names[0], names[1]], speed: 240)) == "2 clips · 10 sec · 240×")
        #expect(SessionRow.detail(copy([names[0], names[1]], speed: 240, withSidecar: false)) == "2 clips · 240×")
    }

    @Test func aMadeVideoJoinsTheKeyButSelectionStillRunsNoPass() {
        let list = names.map(recording)
        let cache = WorkspaceDerivedCache()
        let panel = WorkspacePanel(
            capture: CaptureState(phase: .ready), recordings: list, update: nil, settings: MenuSettings(),
            cache: cache, sessions: [copy([names[0], names[1]])], now: Self.now, calendar: Self.calendar)
        _ = panel.body
        var selection = WorkspaceSelection(nil)
        selection.select(list[1])
        _ = panel.derived(query: "", unfolded: [], selection: selection)
        _ = panel.derived()
        #expect(cache.derives == 1)
        #expect(panel.derived().sessionRows[today]?.count == 1)
        // Another list of sessions is another key.
        let more = WorkspacePanel(
            capture: CaptureState(phase: .ready), recordings: list, update: nil, settings: MenuSettings(),
            cache: cache, sessions: [], now: Self.now, calendar: Self.calendar)
        #expect(more.derived().sessionRows.isEmpty && cache.derives == 2)
    }
}
