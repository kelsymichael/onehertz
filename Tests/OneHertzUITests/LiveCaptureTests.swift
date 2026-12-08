import CoreGraphics
import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// A recording's clock, frame count, size and preview change every second. Only the views
/// that show them may read them: when the panel itself read them, every second redid the
/// sorted clips, the day sections and the overview for the whole library.
@MainActor
@Suite struct LiveCaptureTests {
    final class Reads {
        var live = 0
        var pictures = 0
    }

    private func panel(_ reads: Reads, recordings: [Recording]) -> MenuPanel {
        MenuPanel(
            capture: CaptureState(phase: .recording),
            live: {
                reads.live += 1
                return LiveCapture(elapsed: 65, frames: 65, bytes: 1_000_000)
            },
            livePicture: { _ in
                reads.pictures += 1
                return nil
            },
            recordings: recordings, update: nil, settings: MenuSettings())
    }

    private func recording(_ name: String, live: Bool) -> Recording {
        Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")),
            summary: live ? nil : ScreenRecorder.Summary(frames: 60, repeatedFrames: 0, droppedFrames: 0, seconds: 60, bytes: 1),
            bytes: 1, isInProgress: live, playable: [],
            created: Date(timeIntervalSinceReferenceDate: 800_000_000))
    }

    @Test func thePanelLeavesTheLiveValuesToTheViewsThatShowThem() {
        let reads = Reads()
        let panel = panel(reads, recordings: [recording("now", live: true), recording("before", live: false)])
        _ = panel.body
        let sections = panel.sections
        _ = panel.stats
        #expect(reads.live == 0)
        #expect(reads.pictures == 0)

        // The recording in progress, and only it, reads its picture itself.
        let clips = sections.flatMap(\.clips)
        #expect(clips.filter { $0.livePicture != nil }.map(\.recording.name) == ["now"])
    }

    @Test func theCapturePaneReadsTheLiveValues() {
        let reads = Reads()
        let pane = LiveCapturePane(
            state: CaptureState(phase: .recording),
            preview: nil,
            live: {
                reads.live += 1
                return LiveCapture(elapsed: 65, frames: 65, bytes: 1_000_000)
            },
            update: nil, settings: MenuSettings(), actions: MenuActions()) {}
        _ = pane.body
        #expect(reads.live == 1)
        #expect(CaptureState(phase: .recording).with(LiveCapture(elapsed: 65, frames: 65, bytes: 1_000_000)).status
            == CaptureState(phase: .recording, elapsed: 65, frames: 65, bytes: 1_000_000).status)
    }
}
