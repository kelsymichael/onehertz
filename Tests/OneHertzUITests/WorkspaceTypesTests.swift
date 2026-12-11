import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

@MainActor
@Suite struct SpeedLivesWithTheClipsTests {
    @Test func theCapturePaneHoldsNoSpeedAndTheClipsHeaderDoes() {
        let capture = CapturePane.labels(state: CaptureState(phase: .ready), update: nil, settings: MenuSettings(), preview: false).joined(separator: "\n")
        #expect(!capture.contains("Speed") && !capture.contains("faster") && !capture.contains("1 hr"))
        let header = ClipsPane.headerLabel(layout: .grid, speed: .x240, summary: nil)
        #expect(header.contains("speed menu: 60×, 120×, [240×], 480× (Play at 240×)"))
    }

    @Test func theMenuPanelsHeaderCarriesTheSummaryAndItShortensLast() {
        let header = ClipsPane.headerLabel(layout: .grid, speed: .x480, summary: "128 clips · 12.34 GB")
        #expect(header.contains("128 clips · 12.34 GB"))
        #expect(ClipsPane.shortened("128 clips · 12.34 GB") == "128 · 12.34 GB")
        #expect(ClipsPane.shortened("1 clip · 1.05 GB") == "1 · 1.05 GB")
    }
}

/// The workspace's pure helpers, with made-up recordings and strings.
@MainActor
@Suite struct WorkspaceTypesTests {
    private func recording(
        _ name: String, day: Int = 1, frames: Int? = 600, live: Bool = false, interruption: String? = nil,
        playable: Set<RecordingLibrary.Copy.Kind> = []
    ) -> Recording {
        var summary = frames.map {
            ScreenRecorder.Summary(frames: $0, repeatedFrames: 0, droppedFrames: 0, seconds: Double($0), bytes: 1000)
        }
        summary?.interruption = interruption
        return Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")), summary: summary, bytes: 1000,
            isInProgress: live, playable: playable,
            created: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(day) * 86_400))
    }

    private func clip(_ name: String, context: String? = nil, display: String? = nil, frames: Int? = 600, day: Int = 1) -> Clip {
        Clip(recording: recording(name, day: day, frames: frames), details: ClipDetails(context: context, displayName: display))
    }

    // MARK: Selection

    @Test func aSelectionResolvesToNilWhenItsClipIsAbsent() {
        let clips = [clip("a", context: "Notes · Draft"), clip("b", context: "Browser · Example page")]
        var selection = WorkspaceSelection()
        #expect(selection.clip(in: clips) == nil)
        selection.select(clips[1].recording)
        #expect(selection.clip(in: clips)?.recording.name == "b")
        #expect(selection.isSelected(clips[1].recording) && !selection.isSelected(clips[0].recording))
        // Never a fall back to the first clip.
        #expect(selection.clip(in: [clips[0]]) == nil)
        let cleared = selection.clearIfMissing(from: [clips[0]])
        #expect(cleared && selection == .none)
        // Nothing to clear when nothing is selected, or when the clip is still there.
        let nothing = selection.clearIfMissing(from: clips)
        #expect(!nothing)
        selection.select(clips[0].recording)
        let kept = selection.clearIfMissing(from: clips)
        #expect(!kept && selection.id == clips[0].recording.id)
        selection.clear()
        #expect(selection.id == nil)
    }

    @Test func aCommandClickAddsOrRemovesAndAShiftClickSelectsARangeInTheOrderShown() {
        let clips = ["a", "b", "c", "d", "e"].map { clip($0) }
        let shown = clips.map(\.recording.id)
        func names(_ selection: WorkspaceSelection) -> [String] { selection.clips(in: clips).map(\.recording.name) }
        #expect(WorkspaceSelection.Click.kind(command: false, shift: false) == .only)
        #expect(WorkspaceSelection.Click.kind(command: true, shift: false) == .toggle)
        #expect(WorkspaceSelection.Click.kind(command: false, shift: true) == .range)
        // ⌘ wins when both are held.
        #expect(WorkspaceSelection.Click.kind(command: true, shift: true) == .toggle)

        var selection = WorkspaceSelection()
        selection.click(clips[1].recording, .only, in: shown)
        #expect(names(selection) == ["b"] && selection.id == clips[1].recording.id)
        // ⌘-click adds; with several there is no one clip.
        selection.click(clips[3].recording, .toggle, in: shown)
        #expect(names(selection) == ["b", "d"] && selection.id == nil && selection.clip(in: clips) == nil)
        #expect(selection.isSelected(clips[3].recording) && !selection.isSelected(clips[2].recording))
        // ⌘-click on a selected clip takes it out, and one clip left is a single selection again.
        selection.click(clips[1].recording, .toggle, in: shown)
        #expect(names(selection) == ["d"] && selection.clip(in: clips)?.recording.name == "d")
        // A plain click replaces whatever was selected.
        selection.click(clips[0].recording, .toggle, in: shown)
        selection.click(clips[4].recording, .only, in: shown)
        #expect(names(selection) == ["e"])
        // ⇧-click: from the last clicked clip to this one, upwards or downwards, and a
        // second ⇧-click moves the far end, not the start.
        selection.click(clips[2].recording, .range, in: shown)
        #expect(names(selection) == ["c", "d", "e"])
        selection.click(clips[3].recording, .range, in: shown)
        #expect(names(selection) == ["d", "e"])
        selection.click(clips[1].recording, .only, in: shown)
        selection.click(clips[3].recording, .range, in: shown)
        #expect(names(selection) == ["b", "c", "d"])
        // The range follows the order shown, whatever it is.
        selection.click(clips[0].recording, .only, in: shown)
        selection.click(clips[1].recording, .range, in: Array(shown.reversed()))
        #expect(names(selection) == ["a", "b"])
        // With nothing clicked before, or the start no longer shown, ⇧-click selects the one clip.
        var fresh = WorkspaceSelection()
        fresh.click(clips[2].recording, .range, in: shown)
        #expect(names(fresh) == ["c"])
        fresh.click(clips[4].recording, .range, in: [clips[4].recording.id])
        #expect(names(fresh) == ["e"])
    }

    @Test func aSeveralSelectionLetsGoOnlyOfTheClipsNoLongerShown() {
        let clips = ["a", "b", "c"].map { clip($0) }
        var selection = WorkspaceSelection(ids: clips.map(\.recording.id))
        #expect(selection.clips(in: clips).count == 3 && selection.id == nil)
        let unchanged = selection.clearIfMissing(from: clips)
        #expect(!unchanged)
        let dropped = selection.clearIfMissing(from: [clips[0], clips[1]])
        #expect(dropped && selection.clips(in: clips).map(\.recording.name) == ["a", "b"])
        // The range's start went with its clip: the next ⇧-click selects one clip.
        selection.click(clips[0].recording, .range, in: clips.map(\.recording.id))
        #expect(selection.id == clips[0].recording.id)
        selection.click(clips[1].recording, .toggle, in: [])
        selection.clear()
        #expect(selection == .none && selection.clips(in: clips).isEmpty)
    }

    @Test func severalClipsSayWhatGoesIntoOneVideoAndWhatIsLeftOut() {
        // Shown newest first; the video plays oldest first.
        let late = clip("late", context: "Notes · Draft", frames: 1800, day: 3)
        let early = clip("early", context: "Browser · Example page", frames: 2400, day: 1)
        let open = clip("open", frames: nil, day: 2)
        let live = Clip(recording: recording("live", day: 4, frames: nil, live: true), details: ClipDetails())

        let all = SeveralClips([late, early])
        #expect(all.title == "2 clips" && all.summary == "2 clips · 1 h 10 min" && all.note == SeveralClips.orderNote)
        #expect(all.usable.map(\.recording.name) == ["early", "late"] && all.leftOut.isEmpty)
        #expect(all.recordings.map(\.name) == ["early", "late"] && all.canExport)
        #expect(all.estimatedOutput(speed: .x60) == "~1 min 10 sec MP4" && all.estimatedOutput(speed: .x120) == "~35 sec MP4")
        #expect(all.buttonTitle(session: nil) == SessionText.title && !all.isDisabled(session: nil))
        #expect(all.help(speed: .x120, session: nil) == SessionText.help(count: 2, speed: .x120))

        // Its own video in flight: the progress, and nothing to press. Another: dimmed.
        let mine = SessionExport(recordings: Set(all.recordings.map(\.id)), fraction: 0.4)
        #expect(all.isMaking(mine) && all.buttonTitle(session: mine) == "Making one video… 40%" && all.isDisabled(session: mine))
        let other = SessionExport(recordings: ["/made-up/x", "/made-up/y"])
        #expect(!all.isMaking(other) && all.buttonTitle(session: other) == SessionText.title && all.isDisabled(session: other))
        #expect(all.help(speed: .x60, session: other) == SessionText.busyHelp)

        // A recording in progress and one with nothing to read stay selected and are left out.
        let mixed = SeveralClips([live, late, open, early])
        #expect(mixed.clips.count == 4 && mixed.summary == "4 clips · 2 can be exported" && mixed.note == SeveralClips.leftOutNote)
        #expect(mixed.usable.map(\.recording.name) == ["early", "late"] && mixed.leftOut.map(\.recording.name) == ["live", "open"])
        #expect(mixed.recordings.map(\.name) == ["early", "late"])
        #expect(SeveralClips.leftOutReason(live) == "Recording now" && SeveralClips.leftOutReason(open) == "Nothing to read")

        // Under two usable clips there is no video to make.
        let few = SeveralClips([live, late])
        #expect(few.summary == "2 clips · 1 can be exported" && few.note == SeveralClips.tooFewNote)
        #expect(!few.canExport && few.recordings.isEmpty && few.isDisabled(session: nil) && few.estimatedOutput(speed: .x60) == "—")
        #expect(few.help(speed: .x60, session: nil) == SeveralClips.tooFewNote)
    }

    // MARK: Search

    @Test func searchNeedsEveryWordInAnyCaseOverWhatAPersonReads() {
        let clips = [
            clip("a", context: "Notes · Draft", display: "Built-in Display"),
            clip("b", context: "Browser · Example page", display: "Desk Monitor"),
            clip("c", context: nil, frames: nil),
        ]
        func names(_ query: String) -> [String] { WorkspaceSearch.filter(clips, query: query).map(\.recording.name) }
        #expect(names("") == ["a", "b", "c"] && names("   ") == ["a", "b", "c"])
        #expect(names("notes") == ["a"] && names("NOTES draft") == ["a"])
        #expect(names("notes example") == [])
        #expect(names("example  PAGE") == ["b"])
        // The display's name, the folder name, the tag.
        #expect(names("desk") == ["b"])
        #expect(names("built-in") == ["a"])
        #expect(names("not closed") == ["c"])
        // Before its context is read a clip is "Clip".
        #expect(names("clip") == ["c"])
        #expect(WorkspaceSearch.isActive("x") && !WorkspaceSearch.isActive(" \n"))
    }

    @Test func searchingLeavesMatchesInTheirDaysAndNeverFoldsThemAway() {
        let list = [
            clip("a", context: "Notes · Draft", frames: 20, day: 2), clip("b", context: "Notes · Outline", frames: 30, day: 2),
            clip("c", context: "Browser · Example page", frames: 900, day: 1),
        ]
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000 + 3 * 86_400)
        let sections = ClipSection.sections(list, sort: .newest, now: now, calendar: .current)
        #expect(sections.first?.folded.count == 2)
        #expect(WorkspaceSearch.visible(sections).map(\.recording.name) == ["c"])
        #expect(WorkspaceSearch.visible(sections, unfolded: Set(sections.compactMap(\.day))).count == 3)

        let found = WorkspaceSearch.filter(sections, query: "notes")
        #expect(found.count == 1 && found.first?.folded.isEmpty == true)
        #expect(WorkspaceSearch.visible(found).map(\.recording.name) == ["a", "b"])
        #expect(WorkspaceSearch.filter(sections, query: "zzz").isEmpty)
        #expect(WorkspaceSearch.filter(sections, query: "").count == sections.count)

        let recordings = list.map(\.recording)
        #expect(WorkspaceSearch.summary(visibleCount: 2, recordings: recordings, query: "notes")?.hasPrefix("2 of 3 clips · ") == true)
        #expect(WorkspaceSearch.summary(visibleCount: 3, recordings: recordings, query: "")?.hasPrefix("3 clips · ") == true)
        #expect(WorkspaceSearch.summary(visibleCount: 0, recordings: [], query: "") == nil)
    }

    // MARK: Layout

    @Test func theLayoutDecidesWhichPartsAreShown() {
        var layout = WorkspaceLayout()
        #expect(!layout.showsSelectionBar(hasSelection: true))
        layout.showsInspector = false
        #expect(layout.showsSelectionBar(hasSelection: true) && !layout.showsSelectionBar(hasSelection: false))
        #expect(WorkspaceMetrics.everyColumnWidth == WorkspaceMetrics.sidebarWidth + WorkspaceMetrics.centreMinimumWidth + WorkspaceMetrics.inspectorWidth)
    }

    // MARK: Fitting the wanted columns to the window's width

    private static let all = WorkspaceLayout()
    private static let sidebarOnly = WorkspaceLayout(showsSidebar: true, showsInspector: false)
    private static let inspectorOnly = WorkspaceLayout(showsSidebar: false, showsInspector: true)
    private static let neither = WorkspaceLayout(showsSidebar: false, showsInspector: false)

    @Test func aNarrowingWindowDropsTheInspectorThenTheSidebar() {
        let both = WorkspaceMetrics.everyColumnWidth, sidebar = Self.sidebarOnly.fittingWidth
        #expect(Self.all.fitted(to: both) == Self.all)
        #expect(Self.all.fitted(to: both - 1) == Self.sidebarOnly)
        #expect(Self.all.fitted(to: sidebar) == Self.sidebarOnly)
        #expect(Self.all.fitted(to: sidebar - 1) == Self.neither)
        // Wanted alone, the inspector holds down to its own width beside the centre.
        #expect(Self.inspectorOnly.fitted(to: Self.inspectorOnly.fittingWidth) == Self.inspectorOnly)
        #expect(Self.inspectorOnly.fitted(to: Self.inspectorOnly.fittingWidth - 1) == Self.neither)
    }

    @Test func aWideningWindowBringsBackOnlyWhatThePersonLeftOpen() {
        // The wanted layout is never changed by a width, so widening restores it exactly...
        for wanted in [Self.all, Self.sidebarOnly, Self.inspectorOnly, Self.neither] {
            #expect(wanted.fitted(to: 4000) == wanted)
            // ...and no width shows a column the person closed.
            for width in stride(from: CGFloat(400), through: 1400, by: 1) {
                let shown = wanted.fitted(to: width)
                #expect(wanted.showsSidebar || !shown.showsSidebar)
                #expect(wanted.showsInspector || !shown.showsInspector)
                // The centre column is never squeezed under its minimum.
                #expect(shown.fittingWidth <= max(width, WorkspaceMetrics.centreMinimumWidth))
            }
        }
    }

    @Test func aWidthAndItsStepFitTheSame() {
        #expect(WorkspaceLayout.breakpoints == WorkspaceLayout.breakpoints.sorted())
        #expect(WorkspaceLayout.step(for: .infinity) == WorkspaceMetrics.everyColumnWidth)
        for wanted in [Self.all, Self.sidebarOnly, Self.inspectorOnly, Self.neither] {
            for width in stride(from: CGFloat(400), through: 1400, by: 1) {
                #expect(wanted.fitted(to: WorkspaceLayout.step(for: width)) == wanted.fitted(to: width), "\(width)")
            }
        }
    }

    @Test func openingAPanelAsksForAWindowWideEnoughToShowIt() {
        #expect(Self.all.fitted(to: WorkspaceLayout.widthToShowSidebar).showsSidebar)
        // With the sidebar wanted too, the inspector needs room for both: it gives way first.
        for wanted in [Self.all, Self.sidebarOnly, Self.inspectorOnly, Self.neither] {
            var opened = wanted
            opened.showsInspector = true
            #expect(opened.fitted(to: wanted.widthToShowInspector).showsInspector)
            #expect(!opened.fitted(to: wanted.widthToShowInspector - 1).showsInspector)
        }
    }

    @Test func aWindowGrowsLikeAFinderWindow() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let frame = CGRect(x: 100, y: 100, width: 600, height: 700)
        // Wide enough already: left alone.
        #expect(WindowReach.frame(frame, contentWidth: 600, widenedTo: 600, on: screen) == nil)
        // The left edge stays and the right edge moves out.
        #expect(WindowReach.frame(frame, contentWidth: 600, widenedTo: 998, on: screen) == CGRect(x: 100, y: 100, width: 998, height: 700))
        // Near the screen's right edge the window moves left to stay on it.
        let right = CGRect(x: 800, y: 100, width: 600, height: 700)
        #expect(WindowReach.frame(right, contentWidth: 600, widenedTo: 998, on: screen) == CGRect(x: 442, y: 100, width: 998, height: 700))
        // Never wider than the screen.
        let small = CGRect(x: 0, y: 0, width: 900, height: 600)
        #expect(WindowReach.frame(frame, contentWidth: 600, widenedTo: 998, on: small)?.width == 900)
    }

    @Test func thePanelDrawsTheWantedColumnsThatFit() {
        func sections(_ width: CGFloat?, _ wanted: WorkspaceLayout = WorkspaceLayout()) -> [String] {
            let panel = WorkspacePanel(
                capture: CaptureState(phase: .ready), recordings: [], update: nil, settings: MenuSettings(), layout: wanted,
                initial: .init(width: width))
            return panel.labels.filter { $0.hasPrefix("== ") }
        }
        #expect(sections(nil).contains("== sidebar") && sections(nil).contains("== inspector"))
        let bar = sections(WorkspaceMetrics.everyColumnWidth - 1)
        #expect(bar.contains("== sidebar") && !bar.contains("== inspector"))
        let strip = sections(Self.sidebarOnly.fittingWidth - 1)
        #expect(!strip.contains("== sidebar") && !strip.contains("== inspector"))
        // Closed by the person: closed at any width.
        #expect(!sections(4000, Self.neither).contains("== sidebar") && !sections(4000, Self.neither).contains("== inspector"))
        // The capture controls are in the header at every width: in the toolbar's row from
        // `oneRowHeaderWidth`, a row of their own under it.
        let one = WorkspaceMetrics.oneRowHeaderWidth
        #expect(sections(nil).contains("== capture (in the toolbar's row)") && sections(one).contains("== capture (in the toolbar's row)"))
        #expect(sections(one - 1).contains("== capture (a row under the toolbar)"))
        #expect(sections(440, Self.neither).contains("== capture (a row under the toolbar)"))
    }

    // MARK: Words

    @Test func speedTextIsComputedFromTheSpeed() {
        #expect(WorkspaceText.speedText(.x60) == "1 hr → 1 min")
        #expect(WorkspaceText.speedText(.x120) == "1 hr → 30 sec")
        #expect(WorkspaceText.speedText(.x240) == "1 hr → 15 sec")
        #expect(WorkspaceText.speedText(.x480) == "1 hr → 7.5 sec")
        #expect(WorkspaceText.speedText(.x120, recordedSeconds: 7200) == "2 hr → 1 min")
        #expect(WorkspaceText.duration(0) == "0 sec" && WorkspaceText.duration(90) == "1 min 30 sec")
        #expect(WorkspaceText.duration(3600) == "1 hr" && WorkspaceText.duration(7500) == "2 hr 5 min")
        #expect(WorkspaceText.speedName(.x240) == "240×")
        #expect(WorkspaceText.footer(bytes: 3_040_000_000) == Format.size(3_040_000_000))
    }

    @Test func theInspectorsFiguresFollowTheClip() {
        let closed = clip("a", context: "Notes · Draft", display: "Built-in Display", frames: 1200)
        #expect(WorkspaceText.sourceFrames(for: closed) == "1,200 frames")
        #expect(WorkspaceText.sourceFrames(for: clip("b", frames: 1)) == "1 frame")
        #expect(WorkspaceText.sourceFrames(for: clip("c", frames: nil)) == "—")
        #expect(WorkspaceText.estimatedOutput(for: closed, speed: .x60) == "~20 sec MP4")
        #expect(WorkspaceText.estimatedOutput(for: closed, speed: .x120) == "~10 sec MP4")
        #expect(WorkspaceText.estimatedOutput(for: clip("c", frames: nil), speed: .x60) == "—")
        let live = Clip(recording: recording("now", frames: nil, live: true))
        #expect(WorkspaceText.sourceFrames(for: live) == "Recording…" && WorkspaceText.estimatedOutput(for: live, speed: .x60) == "—")
        let subtitle = WorkspaceText.subtitle(for: closed)
        #expect(subtitle.contains(" at ") && subtitle.hasSuffix(" · Built-in Display"))
        #expect(WorkspaceText.clock(1) == "00:01" && WorkspaceText.clock(83.9) == "01:23" && WorkspaceText.clock(3723) == "1:02:03")
        #expect(WorkspaceText.clock(-5) == "00:00")
    }

    @Test func theExportLabelNamesTheCopyInFlightNotTheSelectedSpeed() {
        #expect(WorkspaceText.exportTitle(speed: .x120, export: nil, isMade: false) == "Export 120×")
        #expect(WorkspaceText.exportTitle(speed: .x120, export: nil, isMade: true) == "Open 120×")
        let flight = (kind: RecordingLibrary.Copy.Kind.share(speed: .x60, height: 1080), fraction: 0.42)
        #expect(WorkspaceText.exportTitle(speed: .x480, export: flight, isMade: false) == "Exporting 60× 42%")
        let full = (kind: RecordingLibrary.Copy.Kind.original(framesPerSecond: 60), fraction: 0.0)
        #expect(WorkspaceText.exportTitle(speed: .x60, export: full, isMade: false) == "Exporting full-size 0%")
    }

    @Test func theDeleteActionIsNamedForWhatItDoes() {
        #expect(WorkspaceText.showInFinderToDeleteTitle == "Show in Finder to Delete…")
        #expect(!WorkspaceText.showInFinderToDeleteTitle.lowercased().contains("trash"))
    }

    // MARK: Playback

    @Test func playbackChoosesTheSpeedThenAnyShareCopyThenNothing() {
        let kinds: Set<RecordingLibrary.Copy.Kind> = [.share(speed: .x240, height: 1080), .share(speed: .x120, height: 1080), .original(framesPerSecond: 60)]
        #expect(ClipPlayback.choose(from: kinds, speed: .x240) == .share(speed: .x240, height: 1080))
        // Not made at this speed: the made copy with the lowest speed.
        #expect(ClipPlayback.choose(from: kinds, speed: .x60) == .share(speed: .x120, height: 1080))
        // A full-size copy is never played inline, and neither is the master.
        #expect(ClipPlayback.choose(from: [.original(framesPerSecond: 60)], speed: .x60) == nil)
        #expect(ClipPlayback.choose(from: [], speed: .x60) == nil)
        #expect(ClipPlayback.none.url == nil && !ClipPlayback.none.canPlay)
        #expect(ClipPlayback(url: URL(fileURLWithPath: "/made-up/share.mp4"), kind: .standard).canPlay)
    }

    // MARK: The app filter

    @Test func aSearchFindsEveryClipThatUsedAnAppNotOnlyTheOnesItLed() {
        let clips = [
            Clip(recording: recording("a"), details: ClipDetails(context: "Notes · Draft", apps: ["Notes", "Browser"])),
            Clip(recording: recording("b"), details: ClipDetails(context: "Browser · Example page", apps: ["Browser"])),
            Clip(recording: recording("c"), details: ClipDetails(context: "Editor · main.swift", apps: ["Editor"])),
            // Its context is not read yet: no app, no match.
            Clip(recording: recording("d")),
        ]
        func names(_ query: String) -> [String] { WorkspaceSearch.filter(clips, query: query).map(\.recording.name) }
        #expect(names("Browser") == ["a", "b"])
        #expect(names("browser") == ["a", "b"] && names("browser draft") == ["a"])
        #expect(names("Editor") == ["c"])
        #expect(WorkspaceSearch.haystack(clips[0]).contains("browser"))
    }

    @Test func anAppChipMatchesTheExactNameAndNeverASubstring() {
        let clips = [
            Clip(recording: recording("a"), details: ClipDetails(context: "Code · main", apps: ["Code"])),
            Clip(recording: recording("b"), details: ClipDetails(context: "Xcode · App", apps: ["Xcode"])),
            Clip(recording: recording("c"), details: ClipDetails(context: "Figma · Menubar", apps: ["Figma", "Code"])),
            Clip(recording: recording("d")),
        ]
        func names(_ filters: ClipFilters, query: String = "") -> [String] {
            WorkspaceSearch.filter(clips, query: query, filters: filters).map(\.recording.name)
        }
        #expect(names(ClipFilters(apps: ["Code"])) == ["a", "c"])
        #expect(names(ClipFilters(apps: ["code"])).isEmpty)
        // The text field is a substring match: "Code" finds Xcode there, and still does.
        #expect(names(ClipFilters(), query: "Code") == ["a", "b", "c"])
        // Within apps, any; with the query's words, all.
        #expect(names(ClipFilters(apps: ["Figma", "Xcode"])) == ["b", "c"])
        #expect(names(ClipFilters(apps: ["Figma", "Xcode"]), query: "menubar") == ["c"])
        #expect(names(ClipFilters()) == ["a", "b", "c", "d"])
    }

    @Test func stateChipsMeetEveryChosenStateAndAcrossKindsAllHold() {
        let closed = ScreenRecorder.Summary(frames: 60, repeatedFrames: 0, droppedFrames: 0, seconds: 60, bytes: 1)
        func made(_ name: String, summary: ScreenRecorder.Summary?, copies: Set<RecordingLibrary.Copy.Kind>) -> Recording {
            Recording(
                folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")), summary: summary, bytes: 1,
                isInProgress: false, playable: copies, created: Date(timeIntervalSinceReferenceDate: 800_000_000))
        }
        var cut = closed
        cut.interruption = "The disk was full."
        let clips = [
            Clip(recording: made("copy", summary: closed, copies: [.standard]), details: ClipDetails(apps: ["Figma"])),
            Clip(recording: made("open", summary: nil, copies: []), details: ClipDetails(apps: ["Figma"])),
            Clip(recording: made("short", summary: cut, copies: [.standard]), details: ClipDetails(apps: ["Notes"])),
            Clip(recording: made("plain", summary: closed, copies: []), details: ClipDetails(apps: ["Notes"])),
        ]
        func names(_ filters: ClipFilters) -> [String] { WorkspaceSearch.filter(clips, query: "", filters: filters).map(\.recording.name) }
        #expect(names(ClipFilters(states: [.hasCopy])) == ["copy", "short"])
        #expect(names(ClipFilters(states: [.notClosed])) == ["open", "short"])
        #expect(names(ClipFilters(states: [.hasCopy, .notClosed])) == ["short"])
        #expect(names(ClipFilters(apps: ["Figma"], states: [.hasCopy])) == ["copy"])
        #expect(names(ClipFilters(apps: ["Figma", "Notes"], states: [.notClosed])) == ["open", "short"])
    }

    @Test func chipTogglesAreOrderedAndRemovable() {
        var filters = ClipFilters()
        #expect(filters.isEmpty && filters.chips.isEmpty)
        filters.toggle(.hasCopy)
        filters.toggle(app: "Figma")
        filters.toggle(app: "Claude")
        #expect(filters.chips == [.app("Claude"), .app("Figma"), .state(.hasCopy)])
        #expect(filters.chips.map(\.title) == ["Claude", "Figma", "Has copy"])
        filters.toggle(app: "Figma")
        filters.takeOff(.state(.hasCopy))
        #expect(filters.chips == [.app("Claude")])
        filters.takeOff(.app("Claude"))
        #expect(filters.isEmpty)
    }

    @Test func aChipMakesTheSummaryCountOfTheFilteredList() {
        let recordings = [recording("a"), recording("b")]
        #expect(WorkspaceSearch.summary(visibleCount: 1, recordings: recordings, query: "", filters: ClipFilters(apps: ["x"]))?.hasPrefix("1 of 2 clips") == true)
        #expect(WorkspaceSearch.summary(visibleCount: 1, recordings: recordings, query: "")?.hasPrefix("2 clips") == true)
    }

    @Test func thePanelFiltersByAnAppChipAndMarksItsRow() {
        let recordings = [recording("a"), recording("b"), recording("c")]
        let used = ["a": ["Notes", "Browser"], "b": ["Browser"], "c": ["Editor"]]
        let apps = [SessionContext.App(name: "Browser", seconds: 900), SessionContext.App(name: "Notes", seconds: 300)]
        func panel(_ filters: ClipFilters, query: String = "") -> WorkspacePanel {
            WorkspacePanel(
                capture: CaptureState(phase: .ready), recordings: recordings,
                details: { ClipDetails(context: "\(used[$0.name]?.first ?? "") · A window", apps: used[$0.name] ?? []) },
                update: nil, settings: MenuSettings(), initial: WorkspacePanel.Initial(query: query, filters: filters), apps: apps)
        }
        let filtered = panel(ClipFilters(apps: ["Browser"]))
        #expect(Set(filtered.visible.map(\.recording.name)) == ["a", "b"])
        #expect(filtered.filteredApp == ["Browser"])
        #expect(filtered.labels.contains { $0.hasPrefix("    button: Browser [filtering] (help: Remove the Browser filter)") })
        #expect(filtered.labels.contains("    button: Notes (help: Show only the clips that used Notes)"))
        #expect(filtered.labels.contains("chips: Browser ×"))
        // The query narrows further; a second app widens within the kind.
        #expect(panel(ClipFilters(apps: ["Browser"]), query: "notes").visible.map(\.recording.name) == ["a"])
        #expect(Set(panel(ClipFilters(apps: ["Browser", "Editor"])).visible.map(\.recording.name)) == ["a", "b", "c"])
        let two = panel(ClipFilters(apps: ["Browser", "Notes"], states: [.hasCopy]))
        #expect(two.labels.contains("chips: Browser ×, Notes ×, Has copy ×") && two.labels.contains("  button: Clear All"))
        #expect(two.visible.isEmpty)
        let plain = panel(ClipFilters())
        #expect(plain.visible.count == 3 && plain.filteredApp.isEmpty)
        #expect(!plain.labels.contains { $0.contains("[filtering]") || $0.hasPrefix("chips:") })
        // The Filter menu lists the overview's apps, ticked when on, day, length, the states and agent input.
        #expect(filtered.labels.contains("menu: Filter (Apps: Browser [on], Notes; Day: Today, Yesterday, Last 7 days; Length: Under 1 min, 1–30 min, Over 30 min; Has copy, Not closed, Agent input)"))
        // No window title in the rows.
        #expect(!filtered.labels.filter { $0.hasPrefix("    button: ") }.contains { $0.contains("A window") })
    }

    // MARK: More chip kinds

    private func made(
        _ name: String, seconds: Double? = 600, live: Bool = false, created: Date? = Date(timeIntervalSinceReferenceDate: 800_000_000),
        display: String? = nil, agentSeconds: Int? = nil
    ) -> Clip {
        let summary = seconds.map { ScreenRecorder.Summary(frames: Int($0), repeatedFrames: 0, droppedFrames: 0, seconds: $0, bytes: 1) }
        let recording = Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")), summary: summary, bytes: 1, isInProgress: live,
            playable: [], created: created)
        let hands = agentSeconds.map { Hands(spans: [Hands.Span(kind: .on, frames: 0..<10), Hands.Span(kind: .agent, frames: 10..<(10 + $0))]) }
        return Clip(recording: recording, details: ClipDetails(displayName: display, hands: hands))
    }

    private func names(_ clips: [Clip], _ filters: ClipFilters, today: Date, calendar: Calendar = .current) -> [String] {
        WorkspaceSearch.filter(clips, query: "", filters: filters, startOfToday: today, calendar: calendar).map(\.recording.name)
    }

    @Test func lengthChipsMatchOnTheRecordedSecondsAndNoneWithoutThem() {
        let clips = [
            made("s59", seconds: 59), made("s60", seconds: 60), made("s1800", seconds: 1800), made("s1801", seconds: 1801),
            made("live", seconds: nil, live: true), made("open", seconds: nil),
        ]
        let today = Date()
        #expect(names(clips, ClipFilters(lengths: [.underMinute]), today: today) == ["s59"])
        #expect(names(clips, ClipFilters(lengths: [.medium]), today: today) == ["s60", "s1800"])
        #expect(names(clips, ClipFilters(lengths: [.over]), today: today) == ["s1801"])
        #expect(names(clips, ClipFilters(lengths: [.underMinute, .over]), today: today) == ["s59", "s1801"])
        #expect(ClipFilters.Length.allCases.map(\.title) == ["Under 1 min", "1–30 min", "Over 30 min"])
    }

    @Test func dayChipsFollowTheCalendarAcrossMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
        }
        let clips = [
            made("now", created: at(10, 9)), made("lateLastNight", created: at(9, 23, 59)), made("earlyLastNight", created: at(9, 0, 0)),
            made("sixAgo", created: at(4, 12)), made("sevenAgo", created: at(3, 23, 59)), made("none", created: nil),
            made("tomorrow", created: at(11, 1)),
        ]
        let today = calendar.startOfDay(for: at(10, 9))
        #expect(names(clips, ClipFilters(days: [.today]), today: today, calendar: calendar) == ["now"])
        #expect(names(clips, ClipFilters(days: [.yesterday]), today: today, calendar: calendar) == ["lateLastNight", "earlyLastNight"])
        #expect(names(clips, ClipFilters(days: [.lastWeek]), today: today, calendar: calendar) == ["now", "lateLastNight", "earlyLastNight", "sixAgo"])
        // Past midnight the same clips move a day: the reference is the day in the key.
        let next = calendar.startOfDay(for: at(11, 0, 1))
        #expect(names(clips, ClipFilters(days: [.today]), today: next, calendar: calendar) == ["tomorrow"])
        #expect(names(clips, ClipFilters(days: [.yesterday]), today: next, calendar: calendar) == ["now"])
        #expect(names(clips, ClipFilters(days: [.today, .yesterday]), today: next, calendar: calendar) == ["now", "tomorrow"])
    }

    @Test func displayAndAgentChipsNeedTheirDetailsAndAcrossKindsAllHold() {
        let clips = [
            made("built", seconds: 30, display: "Built-in Display", agentSeconds: 5),
            made("studio", seconds: 600, display: "Studio Display", agentSeconds: 0),
            made("unnamed", seconds: 600, agentSeconds: 12),
            made("nohands", seconds: 30, display: "Studio Display"),
        ]
        let today = Date()
        #expect(names(clips, ClipFilters(displays: ["Built-in Display"]), today: today) == ["built"])
        #expect(names(clips, ClipFilters(displays: ["Built-in Display", "Studio Display"]), today: today) == ["built", "studio", "nohands"])
        #expect(names(clips, ClipFilters(agentInput: true), today: today) == ["built", "unnamed"])
        #expect(names(clips, ClipFilters(lengths: [.underMinute], displays: ["Studio Display"]), today: today) == ["nohands"])
        #expect(names(clips, ClipFilters(lengths: [.underMinute, .medium], displays: ["Studio Display", "Built-in Display"], agentInput: true), today: today) == ["built"])
    }

    @Test func newChipsAreOrderedToggleAndTakeOffLikeTheOthers() {
        var filters = ClipFilters()
        for chip: ClipFilters.Chip in [.agentInput, .state(.hasCopy), .display("Studio Display"), .length(.over), .day(.today), .app("Figma"), .length(.underMinute)] {
            filters.toggle(chip)
        }
        #expect(filters.chips.map(\.title) == ["Figma", "Today", "Under 1 min", "Over 30 min", "Studio Display", "Has copy", "Agent input"])
        filters.toggle(.length(.over))
        #expect(!filters.lengths.contains(.over))
        filters.chips.forEach { filters.takeOff($0) }
        #expect(filters.isEmpty && filters.chips.isEmpty)
    }

    @Test func theMenuShowsDisplaysOnlyWhenThereAreTwo() {
        #expect(!WorkspaceClipsPane.showsDisplays([]) && !WorkspaceClipsPane.showsDisplays(["Built-in Display"]))
        #expect(WorkspaceClipsPane.showsDisplays(["Built-in Display", "Studio Display"]))
    }
}
