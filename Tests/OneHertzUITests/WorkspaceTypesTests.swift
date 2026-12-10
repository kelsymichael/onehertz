import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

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
        #expect(!layout.showsStrip && !layout.showsSelectionBar(hasSelection: true))
        layout.showsSidebar = false
        #expect(layout.showsStrip)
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
        #expect(strip.contains("== strip") && !strip.contains("== inspector"))
        // Closed by the person: closed at any width.
        #expect(sections(4000, Self.neither).contains("== strip") && !sections(4000, Self.neither).contains("== inspector"))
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
        #expect(WorkspaceText.footer(speed: .x120, bytes: 3_040_000_000).hasPrefix("120× · "))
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

    @Test func aClickOnAnAppSetsTheFilterAndASecondClickClearsIt() {
        #expect(WorkspaceSearch.toggled("", app: "Browser") == "Browser")
        #expect(WorkspaceSearch.toggled("draft", app: "Browser") == "Browser")
        #expect(WorkspaceSearch.toggled("Browser", app: "Browser") == "")
        // Typed by hand, in any case, with space around it: the same filter.
        #expect(WorkspaceSearch.toggled("  browser ", app: "Browser") == "")
        // Another app's row replaces the filter; more words than the name are not that filter.
        #expect(WorkspaceSearch.toggled("Browser", app: "Notes") == "Notes")
        #expect(WorkspaceSearch.toggled("Browser draft", app: "Browser") == "Browser")
        #expect(WorkspaceSearch.isFilter("made-up editor", app: "Made-up  Editor"))
        #expect(!WorkspaceSearch.isFilter("", app: "") && !WorkspaceSearch.isFilter("x", app: " "))
    }

    @Test func theFilteredAppIsOneTheOverviewLists() {
        let apps = [SessionContext.App(name: "Notes", seconds: 900), SessionContext.App(name: "Browser", seconds: 300)]
        #expect(WorkspaceSearch.filteredApp("browser", among: apps) == "Browser")
        #expect(WorkspaceSearch.filteredApp("Notes", among: apps) == "Notes")
        #expect(WorkspaceSearch.filteredApp("note", among: apps) == nil)
        #expect(WorkspaceSearch.filteredApp("", among: apps) == nil)
        #expect(WorkspaceSearch.filteredApp("Notes", among: nil) == nil)
    }

    @Test func thePanelFiltersByAnAppAndMarksItsRow() {
        let recordings = [recording("a"), recording("b"), recording("c")]
        let used = ["a": ["Notes", "Browser"], "b": ["Browser"], "c": ["Editor"]]
        let apps = [SessionContext.App(name: "Browser", seconds: 900), SessionContext.App(name: "Notes", seconds: 300)]
        func panel(_ query: String) -> WorkspacePanel {
            WorkspacePanel(
                capture: CaptureState(phase: .ready), recordings: recordings,
                details: { ClipDetails(context: "\(used[$0.name]?.first ?? "") · A window", apps: used[$0.name] ?? []) },
                update: nil, settings: MenuSettings(), initial: WorkspacePanel.Initial(query: query), apps: apps)
        }
        let filtered = panel("Browser")
        #expect(Set(filtered.visible.map(\.recording.name)) == ["a", "b"])
        #expect(filtered.filteredApp == "Browser")
        #expect(filtered.labels.contains { $0.hasPrefix("    button: Browser [filtering] (help: Show every clip again)") })
        #expect(filtered.labels.contains("    button: Notes (help: Show only the clips that used Notes)"))
        let plain = panel("")
        #expect(plain.visible.count == 3 && plain.filteredApp == nil)
        #expect(!plain.labels.contains { $0.contains("[filtering]") })
        // No window title in the rows.
        #expect(!filtered.labels.filter { $0.hasPrefix("    button: ") }.contains { $0.contains("A window") })
    }
}
