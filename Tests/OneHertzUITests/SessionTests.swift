import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// Several clips as one video: which recordings go in, and the button on a day's heading.
@MainActor
@Suite struct SessionTests {
    private static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func recording(_ name: String, minute: Int, frames: Int? = 600, live: Bool = false) -> Recording {
        Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")),
            summary: frames.map { ScreenRecorder.Summary(frames: $0, repeatedFrames: 0, droppedFrames: 0, seconds: Double($0), bytes: 1000) },
            bytes: 1000, isInProgress: live, playable: [], created: Self.start.addingTimeInterval(Double(minute) * 60))
    }

    @Test func aSessionTakesClosedRecordingsOldestFirst() {
        let clips = [
            Clip(recording: recording("live", minute: 50, frames: nil, live: true)),
            Clip(recording: recording("c", minute: 30)),
            Clip(recording: recording("open", minute: 20, frames: nil)),
            Clip(recording: recording("a", minute: 0)),
            Clip(recording: recording("b", minute: 10)),
        ]
        // The list is newest first; the video plays in the order things happened.
        #expect(SessionText.recordings(clips).map(\.name) == ["a", "b", "c"])
        // One clip is not a session; neither is one closed clip beside a live one.
        #expect(SessionText.recordings([clips[1]]).isEmpty)
        #expect(SessionText.recordings([clips[0], clips[1], clips[2]]).isEmpty)
        #expect(SessionText.recordings([]).isEmpty)
    }

    @Test func theButtonSaysWhatItMakesAndHowFarItHasGot() {
        #expect(SessionText.help(count: 5, speed: .x120).hasPrefix("Make one 120× video of these 5 clips, in the order they were recorded"))
        #expect(SessionText.help(count: 5, speed: .x120).contains("The clips stay as they are"))
        #expect(SessionText.progress(0) == "Making one video… 0%")
        #expect(SessionText.progress(0.404) == "Making one video… 40%")
        #expect(SessionText.progress(7) == "Making one video… 100%")
    }

    @Test func aDayWithTwoOrMoreClipsOffersOneVideoAndSaysWhenItIsBeingMade() {
        let recordings = [recording("b", minute: 10), recording("a", minute: 0)]
        func labels(_ session: SessionExport?, _ list: [Recording] = recordings) -> [String] {
            WorkspacePanel(
                capture: CaptureState(phase: .ready), recordings: list, update: nil, settings: MenuSettings(playSpeed: .x120),
                session: session, now: Self.start.addingTimeInterval(3600)
            ).labels
        }
        #expect(labels(nil).contains { $0.hasPrefix("  button: One Video · 2 clips → 10 sec at 120× (help: Make one 120× video of these 2 clips") })
        let making = labels(SessionExport(recordings: ["a", "b"].reduce(into: Set<Recording.ID>()) { set, name in
            set.insert(recordings.first { $0.name == name }!.id)
        }, fraction: 0.25))
        #expect(making.contains("  Making one video… 25%"))
        #expect(!making.contains { $0.contains("button: One Video") })
        // Another set is being made: the button waits.
        let other = labels(SessionExport(recordings: ["elsewhere"]))
        #expect(other.contains { $0.hasPrefix("  button: One Video · 2 clips → 10 sec at 120× (dimmed) (help: Another video is being made)") })
        // One clip in the day: no button.
        #expect(!labels(nil, [recordings[0]]).contains { $0.contains("button: One Video") })
    }
}
