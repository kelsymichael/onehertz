import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// A recording's clock, frame count, size and preview change every second. In the workspace
/// only the header's clock, the popover's preview and the recording's own picture may read them: when the panel
/// itself did, every second redid the sorted clips, the day sections and the overview.
@MainActor
@Suite struct WorkspaceLiveTests {
    final class Reads {
        var live = 0
        var pictures = 0
        var context: [String] = []
        var appeared: [String] = []
    }

    private func recording(_ name: String, live: Bool) -> Recording {
        Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")),
            summary: live ? nil : ScreenRecorder.Summary(frames: 60, repeatedFrames: 0, droppedFrames: 0, seconds: 60, bytes: 1),
            bytes: 1, isInProgress: live, playable: [],
            created: Date(timeIntervalSinceReferenceDate: 800_000_000))
    }

    private func panel(
        _ reads: Reads, recordings: [Recording], layout: WorkspaceLayout = WorkspaceLayout(), initial: WorkspacePanel.Initial = .init()
    ) -> WorkspacePanel {
        var actions = MenuActions()
        actions.wantContext = { reads.context.append($0.name) }
        actions.appear = { reads.appeared.append($0.name) }
        return WorkspacePanel(
            capture: CaptureState(phase: .recording),
            live: {
                reads.live += 1
                return LiveCapture(elapsed: 65, frames: 65, bytes: 1_000_000)
            },
            livePicture: { _ in
                reads.pictures += 1
                return nil
            },
            recordings: recordings, update: nil, settings: MenuSettings(), layout: layout, actions: actions, initial: initial)
    }

    @Test func thePanelLeavesTheLiveValuesToTheViewsThatShowThem() {
        let reads = Reads()
        let recordings = [recording("now", live: true), recording("before", live: false)]
        let selected = recordings[1].id
        for layout in [
            WorkspaceLayout(), WorkspaceLayout(showsSidebar: false), WorkspaceLayout(showsInspector: false),
            WorkspaceLayout(showsSidebar: false, showsInspector: false),
        ] {
            let panel = panel(reads, recordings: recordings, layout: layout, initial: .init(selected: selected))
            _ = panel.body
            _ = panel.sections
            _ = panel.stats
            _ = panel.visible
            _ = panel.selectedClip
            _ = panel.summary
            _ = panel.labels
        }
        #expect(reads.live == 0)
        #expect(reads.pictures == 0)

        // The recording in progress, and only it, reads its picture itself.
        let clips = panel(reads, recordings: recordings).sections.flatMap(\.clips)
        #expect(clips.filter { $0.livePicture != nil }.map(\.recording.name) == ["now"])
    }

    @Test func theInspectorOfTheRecordingInProgressDrawsTheLivePictureInItsLeaf() {
        let reads = Reads()
        let recordings = [recording("now", live: true), recording("before", live: false)]
        for layout in [WorkspaceLayout(), WorkspaceLayout(showsSidebar: false)] {
            let panel = panel(reads, recordings: recordings, layout: layout, initial: .init(selected: recordings[0].id))
            _ = panel.body
            _ = panel.labels
            // The selected clip carries the reader, and nothing in the panel has called it.
            let read = panel.selectedClip?.livePicture
            #expect(read != nil)
            #expect(reads.pictures == 0)
            // The inspector hands it to the picture alone (`ClipPicture` calls it in its body).
            let player = InspectorPlayer(
                picture: nil, playback: .none, speed: .x60, isMaking: false, make: {}, copySeconds: nil
            ).canMake(false).live(read)
            _ = player.body
            #expect(reads.pictures == 0)
            _ = ClipPicture(image: nil, live: player.live).body
            #expect(reads.pictures == 1)
            reads.pictures = 0
        }
        // A closed recording has no reader, so the inspector plays or makes a copy as before.
        let closed = panel(reads, recordings: recordings, initial: .init(selected: recordings[1].id))
        #expect(closed.selectedClip?.livePicture == nil)
    }

    @Test func theHeadersClockReadsTheLiveValues() {
        let reads = Reads()
        let clock = LiveClock(state: CaptureState(phase: .recording)) {
            reads.live += 1
            return LiveCapture(elapsed: 65, frames: 65, bytes: 1_000_000)
        }
        _ = clock.body
        #expect(reads.live == 1)
    }

    @Test func aSearchAsksForContextAndNeverForPictures() {
        let reads = Reads()
        let recordings = [recording("now", live: true), recording("a", live: false), recording("b", live: false)]
        // No search: nothing is asked for.
        panel(reads, recordings: recordings).askForSearchContext()
        #expect(reads.context.isEmpty)
        // A search asks for every closed clip's context, through `wantContext` alone.
        panel(reads, recordings: recordings, initial: .init(query: "notes")).askForSearchContext()
        #expect(reads.context == ["a", "b"])
        #expect(reads.appeared.isEmpty)
    }

    @Test func theWordsOfEveryStateAreListed() {
        let reads = Reads()
        let recordings = [recording("a", live: false)]
        let open = panel(reads, recordings: recordings, initial: .init(selected: recordings[0].id)).labels
        #expect(open.contains("== toolbar") && open.contains("== sidebar") && open.contains("== clips") && open.contains("== inspector"))
        #expect(open.contains { $0.hasPrefix("== capture") })
        #expect(open.contains { $0.contains("Source Frames") })
        let stripped = panel(reads, recordings: recordings, layout: WorkspaceLayout(showsSidebar: false, showsInspector: false), initial: .init(selected: recordings[0].id)).labels
        #expect(stripped.contains { $0.hasPrefix("== capture") } && stripped.contains("== selection bar"))
        #expect(!stripped.contains("== sidebar") && !stripped.contains("== inspector"))
        // Nothing selected: no bar, and the inspector says so.
        let none = panel(reads, recordings: recordings, layout: WorkspaceLayout(showsInspector: false)).labels
        #expect(!none.contains("== selection bar"))
        let empty = panel(reads, recordings: recordings).labels
        #expect(empty.contains { $0.contains(ClipInspector.emptyTitle) })
        // The library panel's other choice lists the made videos in place of the clips.
        let videos = panel(reads, recordings: recordings, initial: .init(scope: .madeVideos)).labels
        #expect(videos.contains("== made videos") && !videos.contains("== clips"))
        #expect(videos.contains { $0.hasPrefix("  [Made Videos] 0") })
    }
}
