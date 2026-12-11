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

    // MARK: The strip of a video's clips

    private func recording(_ name: String, frames: Int) -> Recording {
        Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")),
            summary: ScreenRecorder.Summary(frames: frames, repeatedFrames: 0, droppedFrames: 0, seconds: Double(frames), bytes: 1000),
            bytes: 1000, isInProgress: false, playable: [], created: SessionPlacement.date(named: name, calendar: Self.calendar))
    }

    @Test func theStripGivesEachClipItsShareOfTheVideoInPlayOrder() {
        // Listed newest first; the video plays oldest first.
        let clips = sections([recording(names[1], frames: 1800), recording(names[0], frames: 600)]).flatMap(\.clips)
        let sequence = SeveralClips(clips).sequence(speed: .x60)
        #expect(sequence.map(\.number) == [1, 2])
        #expect(sequence.map(\.id) == [names[0], names[1]].map { name in clips.first { $0.recording.name == name }!.recording.id })
        #expect(abs(sequence[0].fraction - 0.25) < 0.01 && abs(sequence[1].fraction - 0.75) < 0.01)
        #expect(sequence[0].help.hasPrefix("1. ") && sequence[0].help.hasSuffix("25% of the video"))
        let labels = SeveralClipsInspector.labels(several: SeveralClips(clips), speed: .x60, session: nil, now: Self.now, calendar: Self.calendar)
        #expect(labels.contains("strip: 1 25% · 2 75%"))
    }

    @Test func thePreviewStartsAtTheFirstClipAndFollowsThePickedOneWhileItIsSelected() {
        let clips = sections([recording(names[1], frames: 1800), recording(names[0], frames: 600)]).flatMap(\.clips)
        let several = SeveralClips(clips)
        let first = several.usable[0], second = several.usable[1]
        #expect(first.recording.name == names[0])
        #expect(SeveralClipsInspector.previewed(several, picked: nil)?.recording.id == first.recording.id)
        #expect(SeveralClipsInspector.previewed(several, picked: second.recording.id)?.recording.id == second.recording.id)
        // A picked clip that is no longer selected: the first again.
        #expect(SeveralClipsInspector.previewed(several, picked: "gone")?.recording.id == first.recording.id)
        #expect(SeveralClipsInspector.previewCaption(several, clip: second).hasPrefix("Clip 2 of 2 · "))
        // With no copy the preview is a picture and offers to make none; with one it plays it.
        let plain = SeveralClipsInspector.labels(several: several, speed: .x60, session: nil, now: Self.now, calendar: Self.calendar)
        #expect(plain.contains { $0.hasPrefix("preview: Clip 1 of 2 · ") })
        #expect(plain.contains("player: picture only"))
        #expect(!plain.contains { $0.contains(InspectorPlayer.makeTitle(.x60)) })
        let kind = RecordingLibrary.Copy.Kind.share(speed: .x60, height: RecordingLibrary.Copy.Kind.standardHeight)
        let made = SeveralClipsInspector.labels(
            several: several, speed: .x60, session: nil, now: Self.now, calendar: Self.calendar,
            playback: { _ in ClipPlayback(url: URL(fileURLWithPath: "/made-up/share.mp4"), kind: kind) })
        #expect(made.contains { $0.hasPrefix("player: plays the 60× copy") })
    }

    @Test func aSegmentIsNeverTooNarrowToSeeAndTheStripIsNeverOverfull() {
        // A sliver keeps the minimum, and the others give up the room for it.
        let fit = SeveralClips.widths([0.9, 0.001, 0.099], in: 200, spacing: 2, minimum: 4)
        #expect(fit.widths[1] == 4)
        #expect(abs(fit.widths.reduce(0, +) + fit.spacing * 2 - 200) < 0.001)
        #expect(fit.widths[0] > fit.widths[2] && fit.widths[2] > 4)
        // More clips than the minimum has room for: equal shares, no gaps.
        let crowded = SeveralClips.widths(Array(repeating: 0.01, count: 100), in: 200, spacing: 2, minimum: 4)
        #expect(crowded.spacing == 0 && crowded.widths.allSatisfy { abs($0 - 2) < 0.001 })
        // Nothing to count: equal shares.
        let unknown = SeveralClips.widths([0, 0], in: 102, spacing: 2, minimum: 4)
        #expect(unknown.widths == [50, 50])
        #expect(SeveralClips.widths([], in: 200).widths.isEmpty)
    }

    // MARK: The person's own play order

    @Test func aDraggedOrderIsTheOrderTheVideoPlaysAndIsMade() {
        let clips = sections([recording(names[0]), recording(names[1]), recording(names[2])]).flatMap(\.clips)
        func id(_ name: String) -> Recording.ID { clips.first { $0.recording.name == name }!.recording.id }
        let recorded = SeveralClips(clips)
        #expect(recorded.usable.map(\.recording.name) == [names[2], names[0], names[1]])
        #expect(!recorded.isCustomOrder && recorded.note == SeveralClips.orderNote)
        // The last clip dragged to the top.
        let order = recorded.moved(from: 2, to: 0)
        #expect(order == [id(names[1]), id(names[2]), id(names[0])])
        let mine = SeveralClips(clips, order: order)
        #expect(mine.isCustomOrder && mine.note == SeveralClips.customOrderNote)
        #expect(mine.recordings.map(\.name) == [names[1], names[2], names[0]])
        #expect(mine.sequence(speed: .x60).map(\.id) == order)
        #expect(mine.help(speed: .x60, session: nil).contains("in your order"))
        // A video made in the recorded order is not this one; one made in this order is.
        #expect(mine.existing(speed: .x60, in: [copy([names[2], names[0], names[1]])]) == nil)
        #expect(mine.existing(speed: .x60, in: [copy([names[1], names[2], names[0]])]) != nil)
        // Dragged back to the recorded order, it is no longer the person's.
        #expect(!SeveralClips(clips, order: recorded.usable.map(\.recording.id)).isCustomOrder)
        // A clip the order does not name follows the ones it does.
        #expect(SeveralClips(clips, order: [id(names[1])]).usable.map(\.recording.name) == [names[1], names[2], names[0]])
    }

    @Test func theSelectionKeepsTheOrderThroughACommandClickAndLetsGoOnAPlainOne() {
        let all = [recording(names[0]), recording(names[1]), recording(names[2])]
        var selection = WorkspaceSelection(ids: all.map(\.id))
        selection.reorder([all[2].id, all[0].id, all[1].id])
        #expect(selection.order == [all[2].id, all[0].id, all[1].id])
        selection.toggle(all[0])
        #expect(selection.order == [all[2].id, all[1].id])
        selection.reorder([])
        #expect(selection.order.isEmpty)
        selection.reorder([all[1].id, all[2].id])
        selection.select(all[1])
        #expect(selection.order.isEmpty)
    }

    @Test func aDraggedRowLandsWhereItIsDroppedAndTheOthersStandAside() {
        let pitch = SeveralClipsInspector.rowPitch
        #expect(SeveralClipsInspector.target(from: 0, offset: pitch * 1.6, count: 4) == 2)
        #expect(SeveralClipsInspector.target(from: 3, offset: -pitch * 9, count: 4) == 0)
        #expect(SeveralClipsInspector.target(from: 1, offset: pitch * 0.4, count: 4) == 1)
        // Dragged down from 0 to 2: rows 1 and 2 move up, row 3 stays.
        #expect((0..<4).map { SeveralClipsInspector.shift(index: $0, from: 0, target: 2) } == [0, -pitch, -pitch, 0])
        // Dragged up from 3 to 1: rows 1 and 2 move down.
        #expect((0..<4).map { SeveralClipsInspector.shift(index: $0, from: 3, target: 1) } == [0, pitch, pitch, 0])
    }

    @Test func aMadeVideosStripNeedsEveryClipStillListed() {
        let listed = sections([recording(names[0]), recording(names[1])]).flatMap(\.clips)
        let whole = copy([names[0], names[1]])
        let wholeSources = SessionInspector.sources(of: whole, clips: listed, now: Self.now, calendar: Self.calendar)
        #expect(SessionInspector.sequence(whole, wholeSources).map(\.number) == [1, 2])
        #expect(wholeSources.allSatisfy { $0.clip != nil })
        let partial = copy([names[0], names[1], "2026-12-08_07-00-00"])
        let partialSources = SessionInspector.sources(of: partial, clips: listed, now: Self.now, calendar: Self.calendar)
        #expect(SessionInspector.sequence(partial, partialSources).isEmpty)
        #expect(partialSources.last?.clip == nil)
    }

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

    @Test func aMadeVideoIsAMenuOnTheGridsHeadingAndNoRowInTheListTable() {
        let list = names.map(recording)
        let made = copy([names[0], names[1]], speed: 120)
        for layout in ClipLayout.allCases {
            var settings = MenuSettings(playSpeed: .x120)
            settings.layout = layout
            let lines = WorkspacePanel(
                capture: CaptureState(phase: .ready), recordings: list, update: nil, settings: settings, sessions: [made],
                now: Self.now, calendar: Self.calendar).labels
            // The list layout is a plain table of clips: no day, no session row.
            if layout == .list {
                #expect(!lines.contains { $0.hasPrefix("day: ") || $0.contains("session: ") } && lines.contains { $0.hasPrefix("row: ") })
                continue
            }
            let day = lines.firstIndex { $0.hasPrefix("day: Today") }!
            let firstClip = lines.firstIndex { $0.hasPrefix("clip:") }!
            // On the heading, beside the button: no row between the timeline and the clips.
            let menu = lines.firstIndex { $0.hasPrefix("  menu: 1 video (") }!
            #expect(day < menu && menu < firstClip)
            #expect(!lines.contains { $0.contains("session: ") })
            #expect(lines[menu].contains("Show in Made Videos"))
        }
    }

    @Test func theHeadingsVideosMenuCountsAndNamesEachVideoNewestFirst() {
        #expect(VideosMenu.title(count: 1) == "1 video" && VideosMenu.title(count: 5) == "5 videos")
        let older = copy([names[0], names[1]], speed: 60, made: "2026-12-10_10-30-00")
        let newer = copy([names[0], names[1], names[2]], speed: 120, made: "2026-12-10_13-28-00")
        let title = VideosMenu.itemTitle(newer)
        #expect(title.hasPrefix("Made Dec 10") && title.hasSuffix("3 clips · 10 sec · 120×"))
        let line = VideosMenu.labelLine([newer, older])
        #expect(line.hasPrefix("menu: 2 videos (Made Dec 10"))
        #expect(line.hasSuffix("; \(VideosMenu.showTitle))") && VideosMenu.showTitle == "Show in Made Videos")
        let newerAt = line.range(of: "120×")!.lowerBound
        let olderAt = line.range(of: "2 clips")!.lowerBound
        #expect(newerAt < olderAt)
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
