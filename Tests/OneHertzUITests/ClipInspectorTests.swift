import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// The inspector's labels and button titles, and the inline player's clean-up, with made-up
/// recordings: no screen, no real library, no movie.
@MainActor
@Suite struct ClipInspectorTests {
    private let calendar = Calendar(identifier: .gregorian)
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000 + 86_400)

    private func clip(
        playable: Set<RecordingLibrary.Copy.Kind> = [], live: Bool = false,
        export: (kind: RecordingLibrary.Copy.Kind, fraction: Double)? = nil
    ) -> Clip {
        let summary = live ? nil : ScreenRecorder.Summary(frames: 600, repeatedFrames: 0, droppedFrames: 0, seconds: 600, bytes: 1000)
        let recording = Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/clip")), summary: summary, bytes: 1000,
            isInProgress: live, playable: playable, created: Date(timeIntervalSinceReferenceDate: 800_000_000 + 86_400))
        return Clip(
            recording: recording, details: ClipDetails(context: "Notes · Draft", displayName: "Desk Monitor"), export: export)
    }

    private func share(_ speed: ShareExporter.Speed) -> RecordingLibrary.Copy.Kind {
        .share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight)
    }

    private func labels(_ clip: Clip?, playback: ClipPlayback = .none, speed: ShareExporter.Speed = .x120) -> String {
        ClipInspector.labels(clip: clip, playback: playback, speed: speed, now: now, calendar: calendar).joined(separator: "\n")
    }

    @Test func noClipSaysSoWithAHint() {
        let text = labels(nil)
        #expect(text.contains("No Clip Selected") && text.contains("Select a clip"))
    }

    @Test func aClipWithoutACopyOffersToExportAndToMakeOne() {
        let text = labels(clip())
        #expect(text.contains("button: Export 120× MP4") && !text.contains("(disabled)"))
        #expect(text.contains("player: picture; button: Make 120× Copy"))
        #expect(text.contains("[120× 1 hr → 30 sec]") && text.contains("60× 1 hr → 1 min"))
        #expect(text.contains("Today at") && text.contains("Desk Monitor"))
        #expect(text.contains(WorkspaceText.showInFinderToDeleteTitle) && !text.contains("Trash"))
    }

    @Test func aMadeCopyOpensAndTheTileIsTicked() {
        let made = clip(playable: [share(.x120)])
        let text = labels(made, playback: ClipPlayback(url: URL(fileURLWithPath: "/made-up/copy.mp4"), kind: share(.x120)))
        #expect(text.contains("button: Open 120× MP4"))
        #expect(text.contains("120× ✓") && !text.contains("60× ✓"))
        #expect(text.contains("player: plays the 120× copy"))
    }

    @Test func anExportNamesTheKindBeingMadeNotTheSelectedSpeed() {
        let busy = clip(export: (kind: share(.x60), fraction: 0.4))
        let text = labels(busy, speed: .x240)
        #expect(text.contains("button: Exporting 60× 40% (disabled)"))
        #expect(text.contains("player: picture; Making copy…"))
        #expect(!text.contains("Exporting 240×"))
    }

    @Test func aRecordingInProgressCannotBeExported() {
        let text = labels(clip(live: true))
        #expect(text.contains("(disabled)") && text.contains(ClipInspector.recordingNote))
        #expect(text.contains("player: picture only"))
    }

    @Test func buttonTitlesCoverEveryState() {
        #expect(ClipInspector.exportButtonTitle(speed: .x60, export: nil, isMade: false) == "Export 60× MP4")
        #expect(ClipInspector.exportButtonTitle(speed: .x60, export: nil, isMade: true) == "Open 60× MP4")
        #expect(ClipInspector.exportButtonTitle(speed: .x60, export: (kind: share(.x480), fraction: 0.5), isMade: true) == "Exporting 480× 50%")
    }

    @Test func thePlayerLetsGoOfEverythingWhenTornDown() async {
        weak var weakModel: InspectorPlayerModel?
        weak var weakPlayer: AnyObject?
        do {
            let model = InspectorPlayerModel(url: URL(fileURLWithPath: "/made-up/none.mp4"))
            weakModel = model
            weakPlayer = model.player
            model.tearDown()
            model.tearDown()
            #expect(!model.isPlaying && model.player.currentItem == nil)
        }
        // AVFoundation lets go of its own references a moment later: wait up to 5 s.
        for _ in 0..<100 where weakModel != nil || weakPlayer != nil {
            try? await Task.sleep(for: .milliseconds(50))
        }
        #expect(weakModel == nil)
        #expect(weakPlayer == nil)
    }

    /// A hidden or fully covered window pauses the player; closing it then tears it down.
    /// Only the window notifications themselves need a real window (hand check: play, close
    /// the window, listen; reopen, a new player).
    @Test func hidingThePlayersWindowPausesItAndTearDownStillLetsGo() async {
        weak var weakModel: InspectorPlayerModel?
        do {
            let model = InspectorPlayerModel(url: URL(fileURLWithPath: "/made-up/none.mp4"))
            weakModel = model
            model.pause()
            #expect(!model.isPlaying && model.player.rate == 0)
            model.pause()
            model.tearDown()
            model.pause()
            #expect(model.player.currentItem == nil)
        }
        for _ in 0..<100 where weakModel != nil {
            try? await Task.sleep(for: .milliseconds(50))
        }
        #expect(weakModel == nil)
    }
}
