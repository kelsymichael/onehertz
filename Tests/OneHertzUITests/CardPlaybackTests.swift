import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// Inline playback on a clip card: the one-movie-at-a-time rule, what the round button does
/// and says, and that a stopped card's player is let go. Made-up recordings, no movie.
@MainActor
@Suite struct CardPlaybackTests {
    private let share60 = RecordingLibrary.Copy.Kind.share(speed: .x60, height: RecordingLibrary.Copy.Kind.standardHeight)
    private let share120 = RecordingLibrary.Copy.Kind.share(speed: .x120, height: RecordingLibrary.Copy.Kind.standardHeight)

    private func recording(_ name: String, live: Bool = false, playable: Set<RecordingLibrary.Copy.Kind> = []) -> Recording {
        let summary = live ? nil : ScreenRecorder.Summary(frames: 600, repeatedFrames: 0, droppedFrames: 0, seconds: 600, bytes: 1000)
        return Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")), summary: summary, bytes: 1000,
            isInProgress: live, playable: playable, created: Date(timeIntervalSinceReferenceDate: 800_000_000))
    }

    private func clip(
        _ recording: Recording, export: (kind: RecordingLibrary.Copy.Kind, fraction: Double)? = nil
    ) -> Clip {
        Clip(recording: recording, details: ClipDetails(context: "Notes · Draft"), export: export)
    }

    @Test func oneMovieAtATime() {
        let a = recording("a").id
        let b = recording("b").id
        var state = PlaybackFocusState()
        #expect(state.owner == nil)
        state.claim(.card(a))
        #expect(state.holds(.card(a)) && !state.holds(.card(b)) && !state.holds(.inspector))
        state.claim(.card(b))
        #expect(!state.holds(.card(a)) && state.holds(.card(b)))
        state.claim(.inspector)
        #expect(state.holds(.inspector) && !state.holds(.card(b)))
        // Giving up what is no longer yours changes nothing.
        state.release(.card(b))
        #expect(state.holds(.inspector))
        state.claim(.card(a))
        let token = state.token
        state.claim(.card(a))
        #expect(state.token == token + 1)
        state.release(.card(a))
        #expect(state.owner == nil)
    }

    @Test func aFilterOrSortStopsCardsButNotTheInspector() {
        var state = PlaybackFocusState()
        state.claim(.card(recording("a").id))
        state.stopCards()
        #expect(state.owner == nil)
        state.claim(.inspector)
        state.stopCards()
        #expect(state.holds(.inspector))
    }

    @Test func theFocusObjectFollowsTheState() {
        let focus = PlaybackFocus()
        let id = recording("a").id
        focus.claim(.card(id))
        #expect(focus.holds(.card(id)))
        focus.claim(.inspector)
        #expect(!focus.holds(.card(id)) && focus.holds(.inspector))
        focus.stopCards()
        #expect(focus.holds(.inspector))
        focus.release(.inspector)
        #expect(!focus.holds(.inspector))
    }

    @Test func theButtonPlaysMakesOrDoesNothing() {
        let made = clip(recording("made", playable: [share60]))
        let notMade = clip(recording("none"))
        let live = clip(recording("live", live: true))
        let exporting = clip(recording("busy"), export: (kind: share60, fraction: 0.4))
        #expect(CardPlayMode.mode(for: made, speed: .x60) == .play(share60))
        // Another speed's copy is played when the chosen one is not made.
        #expect(CardPlayMode.mode(for: made, speed: .x240) == .play(share60))
        #expect(CardPlayMode.mode(for: notMade, speed: .x60) == .make)
        #expect(CardPlayMode.mode(for: live, speed: .x60) == .none)
        #expect(CardPlayMode.mode(for: exporting, speed: .x60) == .none)
        // Only a full-size copy: never played inline, so the button makes a share copy.
        let original = clip(recording("full", playable: [.original(framesPerSecond: 60)]))
        #expect(CardPlayMode.mode(for: original, speed: .x60) == .make)
    }

    @Test func theLabelsSayWhatAClickDoes() {
        let made = clip(recording("made", playable: [share60, share120]))
        let notMade = clip(recording("none"))
        let live = clip(recording("live", live: true))
        let exporting = clip(recording("busy"), export: (kind: share60, fraction: 0.4))
        let lines = WorkspaceClipsPane.labels(
            sections: ClipSection.sections([made, notMade, live, exporting], sort: .newest, now: Date(timeIntervalSinceReferenceDate: 800_000_100), calendar: Calendar(identifier: .gregorian)),
            isLibraryEmpty: false, query: "", layout: .grid, notice: nil, selected: nil, speed: .x120)
        #expect(lines.filter { $0.contains("plays the 120× copy here") }.count == 1)
        #expect(lines.filter { $0.contains("play button: makes the 120× copy") }.count == 1)
        // A recording in progress and a copy being made have no play button line.
        #expect(lines.filter { $0.hasPrefix("  play button") }.count == 2)
        #expect(lines.contains { $0.contains("making a copy: 40%") })
        let list = WorkspaceClipsPane.labels(
            sections: ClipSection.sections([made], sort: .newest, now: Date(timeIntervalSinceReferenceDate: 800_000_100), calendar: Calendar(identifier: .gregorian)),
            isLibraryEmpty: false, query: "", layout: .list, notice: nil, selected: nil)
        #expect(!list.contains { $0.hasPrefix("  play button") })
    }

    /// A card that stops playing frees its player: `CardPlayOverlay.stop` is a tear-down of
    /// this model and a nil, which is what this checks.
    @Test func aCardThatStopsLetsGoOfItsPlayer() async {
        weak var weakModel: InspectorPlayerModel?
        weak var weakPlayer: AnyObject?
        var held: InspectorPlayerModel?
        do {
            let model = InspectorPlayerModel(url: URL(fileURLWithPath: "/made-up/none.mp4"))
            weakModel = model
            weakPlayer = model.player
            held = model
        }
        held?.tearDown()
        held = nil
        for _ in 0..<100 where weakModel != nil || weakPlayer != nil {
            try? await Task.sleep(for: .milliseconds(50))
        }
        #expect(weakModel == nil)
        #expect(weakPlayer == nil)
    }
}
