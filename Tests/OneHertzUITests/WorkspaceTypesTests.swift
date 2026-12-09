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
        #expect(WorkspaceMetrics.minimumWidth == WorkspaceMetrics.sidebarWidth + WorkspaceMetrics.centreMinimumWidth + WorkspaceMetrics.inspectorWidth)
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
}
