import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// The workspace's clips pane and selection bar: their words for a closed clip, one that was
/// not closed, one being exported and one still recording. All strings are made up.
@MainActor
@Suite struct WorkspaceClipsTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private static let now = Date(timeIntervalSinceReferenceDate: 800_000_000 + 3 * 3600)
    private static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func recording(
        _ name: String, frames: Int? = 600, live: Bool = false, interruption: String? = nil,
        playable: Set<RecordingLibrary.Copy.Kind> = []
    ) -> Recording {
        var summary = frames.map {
            ScreenRecorder.Summary(frames: $0, repeatedFrames: 0, droppedFrames: 0, seconds: Double($0), bytes: 1000)
        }
        summary?.interruption = interruption
        return Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")), summary: summary, bytes: 5_100_000,
            isInProgress: live, playable: playable, created: Self.start)
    }

    private func clip(
        _ recording: Recording, context: String? = "Notes · Draft",
        export: (kind: RecordingLibrary.Copy.Kind, fraction: Double)? = nil
    ) -> Clip {
        Clip(recording: recording, details: ClipDetails(context: context), export: export)
    }

    private func sections(_ clips: [Clip]) -> [ClipSection] {
        ClipSection.sections(clips, sort: .newest, now: Self.now, calendar: Self.calendar)
    }

    private func pane(_ clips: [Clip], layout: ClipLayout = .grid, query: String = "", selected: Set<Recording.ID> = []) -> [String] {
        WorkspaceClipsPane.labels(
            sections: sections(clips), isLibraryEmpty: clips.isEmpty, query: query, layout: layout, notice: nil, selected: selected)
    }

    private let share60 = RecordingLibrary.Copy.Kind.share(speed: .x60, height: RecordingLibrary.Copy.Kind.standardHeight)

    @Test func aClosedClipsCardLineHasTheTimeAndTheCopiesMade() {
        let closed = clip(recording("closed", playable: [share60]))
        #expect(WorkspaceClipText.infoLabel(closed).hasSuffix(" · ✓ 60×"))
        let plain = clip(recording("plain"))
        #expect(WorkspaceClipText.infoLabel(plain) == plain.detail(grouped: true))
        let lines = pane([closed], selected: [closed.recording.id])
        #expect(lines.contains("header: CLIPS · 1 clip · \(Format.size(5_100_000))"))
        #expect(lines.contains("clip: Notes · Draft [selected]"))
        #expect(lines.contains { $0.hasPrefix("day: Today") })
        #expect(lines.contains { $0.contains(WorkspaceText.showInFinderToDeleteTitle) && $0.contains(WorkspaceClipText.copyPathTitle) })
        #expect(!lines.joined().contains("Trash"))
    }

    @Test func aClipThatWasNotClosedShowsTheWarningOnItsLine() {
        let open = clip(recording("open", frames: nil))
        #expect(WorkspaceClipText.infoLabel(open).contains("not closed"))
        let cut = clip(recording("cut", interruption: "Made-up reason"))
        #expect(WorkspaceClipText.infoLabel(cut).contains("cut short"))
        #expect(pane([open], layout: .list).contains { $0.contains("[not closed]") })
    }

    @Test func aClipBeingExportedShowsItsProgress() {
        let busy = clip(recording("busy"), export: (share60, 0.4))
        #expect(pane([busy]).contains("  making a copy: 40%"))
        #expect(!busy.canPlay)
    }

    @Test func aRecordingInProgressIsALivePictureWithNoLength() {
        let live = clip(recording("live", frames: nil, live: true), context: nil)
        let lines = pane([live])
        #expect(lines.contains("clip: Recording now"))
        #expect(lines.contains("  picture: live preview"))
        #expect(live.recordedLength == nil)
    }

    @Test func theEmptyStatesNameTheirCause() {
        #expect(pane([]).contains { $0.contains(ClipsPane.emptyTitle) })
        let none = WorkspaceClipsPane.labels(
            sections: [], isLibraryEmpty: false, query: "made-up", layout: .grid, notice: nil, selected: [])
        #expect(none.contains { $0.contains(WorkspaceClipsPane.noMatchTitle) && $0.contains("made-up") })
        #expect(none.contains { $0.contains("button: Clear Filter") })
    }

    @Test func theBarSaysWhenAndHowBigAndWhetherItIsExported() {
        func line(_ clip: Clip) -> String { SelectionBar.metadata(for: clip, now: Self.now, calendar: Self.calendar) }
        let time = Format.time(Self.start)
        #expect(line(clip(recording("a"))) == "Today \(time) · \(Format.size(5_100_000)) · Not yet exported")
        #expect(line(clip(recording("b", playable: [share60]))).hasSuffix("· Made 60×"))
        #expect(line(clip(recording("c"), export: (share60, 0.25))).hasSuffix("Making a copy… 25%"))
        #expect(line(clip(recording("d", frames: nil, live: true))).hasSuffix("Recording now"))
    }

    @Test func theBarsButtonsFollowTheClip() {
        func labels(_ clip: Clip, _ speed: ShareExporter.Speed = .x120) -> [String] {
            SelectionBar.labels(clip: clip, speed: speed, now: Self.now, calendar: Self.calendar)
        }
        let closed = labels(clip(recording("a")))
        #expect(closed.contains("speed: 60× [120×] 240× 480×"))
        #expect(closed.contains { $0.hasPrefix("button: Export 120×") && !$0.contains("(disabled)") })
        #expect(closed.contains("button: Inspect"))
        #expect(closed.contains { $0.hasPrefix("icons: Play, Show in Finder, Show in Finder to Delete…") })
        let made = labels(clip(recording("b", playable: [share60])), .x60)
        #expect(made.contains { $0.hasPrefix("button: Open 60×") })
        let busy = labels(clip(recording("c"), export: (share60, 0.5)))
        #expect(busy.contains { $0.hasPrefix("button: Exporting 60× 50% (disabled)") })
        #expect(busy.contains { $0.hasPrefix("icons: Play (disabled)") })
        let live = labels(clip(recording("d", frames: nil, live: true)))
        #expect(live.contains { $0.hasPrefix("button: Export 120× (disabled)") })
    }
}
