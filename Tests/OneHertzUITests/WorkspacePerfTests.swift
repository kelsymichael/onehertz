import AppKit
import CoreGraphics
import Foundation
import Observation
import SwiftUI
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// Small events must not redo the library, and a player exists only after Play. Made-up
/// recordings and files; no movie is opened.
@MainActor
@Suite struct WorkspacePerfTests {
    private static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func recording(_ name: String, playable: Set<RecordingLibrary.Copy.Kind> = []) -> Recording {
        Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")),
            summary: ScreenRecorder.Summary(frames: 600, repeatedFrames: 0, droppedFrames: 0, seconds: 600, bytes: 1000),
            bytes: 1000, isInProgress: false, playable: playable, created: Self.start)
    }

    private final class Inputs {
        var context: String? = "Notes · Draft"
        var fraction: Double?
    }

    private func panel(_ recordings: [Recording], _ inputs: Inputs = Inputs(), cache: WorkspaceDerivedCache) -> WorkspacePanel {
        WorkspacePanel(
            capture: CaptureState(phase: .saving), recordings: recordings,
            details: { _ in ClipDetails(context: inputs.context) },
            exporting: { _ in inputs.fraction.map { (RecordingLibrary.Copy.Kind.standard, $0) } },
            update: nil, settings: MenuSettings(), cache: cache, now: Self.start)
    }

    // MARK: Small events do not run the library pass

    @Test func selectionPreferencesAndPlayingStateRunNoPass() {
        let recordings = [recording("a"), recording("b"), recording("c")]
        let cache = WorkspaceDerivedCache()
        let panel = panel(recordings, cache: cache)
        _ = panel.body
        #expect(cache.derives == 1)
        #expect(cache.statsBuilds == 1)

        // A selection changes what `selected` is, not what is derived. Preferences opening,
        // the focus and the playing state are not inputs at all: only `body` runs again.
        var selection = WorkspaceSelection(nil)
        selection.select(recordings[1])
        let derived = panel.derived(query: "", unfolded: [], selection: selection)
        let focus = PlaybackFocus()
        focus.claim(.inspector)
        focus.claim(.card(recordings[0].id))
        focus.release(.card(recordings[0].id))
        _ = panel.body
        _ = panel.body
        _ = panel.derived()
        #expect(cache.derives == 1)
        #expect(cache.statsBuilds == 1)
        #expect(derived.selected?.recording.id == recordings[1].id)
        // Several selected: the same pass, and no one clip.
        selection.toggle(recordings[2])
        let several = panel.derived(query: "", unfolded: [], selection: selection)
        #expect(cache.derives == 1)
        #expect(several.selected == nil && several.several?.clips.count == 2 && several.hasSelection)
        #expect(derived.sectionIDs.flatMap { $0 }.count == 3 && derived.visibleIDs.count == 3)
    }

    @Test func aQueryRunsOnePassAndLeavesTheOverviewAlone() {
        let cache = WorkspaceDerivedCache()
        let panel = panel([recording("a"), recording("b")], cache: cache)
        _ = panel.body
        let none = WorkspaceSelection(nil)
        _ = panel.derived(query: "notes", unfolded: [], selection: none)
        _ = panel.derived(query: "notes", unfolded: [], selection: none)
        #expect(cache.derives == 2)
        #expect(cache.statsBuilds == 1)
        _ = panel.derived(query: "notes d", unfolded: [], selection: none)
        _ = panel.stats
        #expect(cache.derives == 3)
        #expect(cache.statsBuilds == 1)
    }

    @Test func aKeystrokeReusesTheUnfilteredListAndItsSearchText() {
        let cache = WorkspaceDerivedCache()
        let panel = panel([recording("a"), recording("b")], cache: cache)
        _ = panel.body
        let none = WorkspaceSelection(nil)
        _ = panel.derived(query: "n", unfolded: [], selection: none)
        _ = panel.derived(query: "no", unfolded: [], selection: none)
        let found = panel.derived(query: "notes dra", unfolded: [], selection: none)
        #expect(cache.derives == 4)
        #expect(cache.bases == 1)
        #expect(found.visibleIDs.count == 2)
        #expect(panel.derived(query: "zzz", unfolded: [], selection: none).visibleIDs.isEmpty)
    }

    @Test func onlyTheStartOfASearchAsksForEveryContext() {
        #expect(WorkspacePanel.startsSearch(from: "", to: "n"))
        #expect(WorkspacePanel.startsSearch(from: "  ", to: "n"))
        #expect(!WorkspacePanel.startsSearch(from: "n", to: "no"))
        #expect(!WorkspacePanel.startsSearch(from: "no", to: ""))
    }

    @Test func sixKeystrokesMakeOneBaseSixFiltersAndOneRoundOfAsks() {
        let recordings = [recording("a"), recording("b"), recording("c")]
        let cache = WorkspaceDerivedCache()
        let panel = panel(recordings, cache: cache)
        _ = panel.body
        let none = WorkspaceSelection(nil)
        var asked: [String] = []
        var previous = ""
        for typed in ["n", "no", "not", "note", "notes", "notes "] {
            asked += WorkspacePanel.contextRequests(
                oldQuery: previous, newQuery: typed, oldRecordings: recordings, newRecordings: recordings).map(\.name)
            _ = panel.derived(query: typed, unfolded: [], selection: none)
            previous = typed
        }
        #expect(cache.bases == 1)
        #expect(cache.derives == 7)  // the empty query of the first body, then six filters
        #expect(asked.count == recordings.count)  // one round, at the first keystroke
        // A recording that arrives mid-search is asked for alone; clearing the field asks nobody.
        let late = recording("d")
        #expect(WorkspacePanel.contextRequests(oldQuery: "notes", newQuery: "notes", oldRecordings: recordings, newRecordings: recordings + [late]).map(\.name) == ["d"])
        #expect(WorkspacePanel.contextRequests(oldQuery: "notes", newQuery: "", oldRecordings: recordings, newRecordings: recordings).isEmpty)
    }

    @Test func aChipToggleMakesOneFilterPassAndNoNewBase() {
        let recordings = [recording("a"), recording("b"), recording("c")]
        let cache = WorkspaceDerivedCache()
        let panel = panel(recordings, cache: cache)
        _ = panel.body
        let none = WorkspaceSelection(nil)
        #expect(cache.derives == 1 && cache.bases == 1)
        _ = panel.derived(query: "", unfolded: [], selection: none, filters: ClipFilters(apps: ["Notes"]))
        #expect(cache.derives == 2 && cache.bases == 1)
        _ = panel.derived(query: "", unfolded: [], selection: none, filters: ClipFilters(apps: ["Notes"], states: [.hasCopy]))
        _ = panel.derived(query: "dra", unfolded: [], selection: none, filters: ClipFilters(apps: ["Notes"], states: [.hasCopy]))
        #expect(cache.derives == 4 && cache.bases == 1)
        // The same chips again are the same key: no pass.
        _ = panel.derived(query: "dra", unfolded: [], selection: none, filters: ClipFilters(apps: ["Notes"], states: [.hasCopy]))
        #expect(cache.derives == 4)
    }

    @Test func lengthAndDayChipsStartNoRoundOfAsksAndTheOthersDo() {
        let recordings = [recording("a"), recording("b"), recording("c")]
        let late = recording("d")
        typealias Panel = WorkspacePanel
        func asked(_ old: ClipFilters, _ new: ClipFilters, more: [Recording] = []) -> Int {
            Panel.contextRequests(oldQuery: "", newQuery: "", oldFilters: old, newFilters: new, oldRecordings: recordings, newRecordings: recordings + more).count
        }
        #expect(asked(ClipFilters(), ClipFilters(lengths: [.over])) == 0)
        #expect(asked(ClipFilters(), ClipFilters(days: [.today], lengths: [.medium])) == 0)
        #expect(asked(ClipFilters(lengths: [.over]), ClipFilters(days: [.today], lengths: [.over])) == 0)
        // A new recording while only such chips are on asks nobody.
        #expect(asked(ClipFilters(days: [.today]), ClipFilters(days: [.today]), more: [late]) == 0)
        // The first chip that reads context starts the one round, even beside a length chip.
        #expect(asked(ClipFilters(), ClipFilters(displays: ["Studio Display"])) == 3)
        #expect(asked(ClipFilters(), ClipFilters(agentInput: true)) == 3)
        #expect(asked(ClipFilters(lengths: [.over]), ClipFilters(lengths: [.over], agentInput: true)) == 3)
        #expect(asked(ClipFilters(agentInput: true), ClipFilters(lengths: [.over], displays: ["x"], agentInput: true)) == 0)
        // A word still asks for everything.
        #expect(Panel.contextRequests(oldQuery: "", newQuery: "x", oldFilters: ClipFilters(lengths: [.over]), newFilters: ClipFilters(lengths: [.over]), oldRecordings: recordings, newRecordings: recordings).count == 3)
    }

    @Test func aDayOrLengthChipToggleMakesOneFilterPassAndNoNewBase() {
        let recordings = [recording("a"), recording("b"), recording("c")]
        let cache = WorkspaceDerivedCache()
        let panel = panel(recordings, cache: cache)
        _ = panel.body
        let none = WorkspaceSelection(nil)
        _ = panel.derived(query: "", unfolded: [], selection: none, filters: ClipFilters(lengths: [.medium]))
        _ = panel.derived(query: "", unfolded: [], selection: none, filters: ClipFilters(days: [.today], lengths: [.medium], displays: ["X"], agentInput: true))
        #expect(cache.derives == 3 && cache.bases == 1)
    }

    @Test func chipsAskForEveryContextOnceAndLaterOnlyForNewRecordings() {
        let recordings = [recording("a"), recording("b"), recording("c")]
        let late = recording("d")
        let figma = ClipFilters(apps: ["Figma"])
        let both = ClipFilters(apps: ["Figma", "Code"], states: [.hasCopy])
        typealias Panel = WorkspacePanel
        // The first chip starts it: every recording is asked for, once.
        #expect(Panel.contextRequests(oldQuery: "", newQuery: "", oldFilters: ClipFilters(), newFilters: figma, oldRecordings: recordings, newRecordings: recordings).count == 3)
        // More chips, or words beside them, ask nobody.
        #expect(Panel.contextRequests(oldQuery: "", newQuery: "", oldFilters: figma, newFilters: both, oldRecordings: recordings, newRecordings: recordings).isEmpty)
        #expect(Panel.contextRequests(oldQuery: "", newQuery: "x", oldFilters: figma, newFilters: figma, oldRecordings: recordings, newRecordings: recordings).isEmpty)
        // A chip beside a search already running asks nobody; a new recording is asked alone.
        #expect(Panel.contextRequests(oldQuery: "x", newQuery: "x", oldFilters: ClipFilters(), newFilters: figma, oldRecordings: recordings, newRecordings: recordings).isEmpty)
        #expect(Panel.contextRequests(oldQuery: "", newQuery: "", oldFilters: both, newFilters: both, oldRecordings: recordings, newRecordings: recordings + [late]).map(\.name) == ["d"])
        // Taking the last chip off asks nobody, and the query ending beside a chip asks nobody.
        #expect(Panel.contextRequests(oldQuery: "", newQuery: "", oldFilters: figma, newFilters: ClipFilters(), oldRecordings: recordings, newRecordings: recordings).isEmpty)
        #expect(Panel.contextRequests(oldQuery: "x", newQuery: "", oldFilters: figma, newFilters: figma, oldRecordings: recordings, newRecordings: recordings).isEmpty)
    }

    @Test func unfoldingADayRunsOnePass() {
        let cache = WorkspaceDerivedCache()
        let panel = panel([recording("a")], cache: cache)
        _ = panel.body
        _ = panel.derived(query: "", unfolded: [Calendar.current.startOfDay(for: Self.start)], selection: WorkspaceSelection(nil))
        #expect(cache.derives == 2)
    }

    @Test func aPictureAContextOrAnExportTickRunsOnePass() {
        let inputs = Inputs()
        let cache = WorkspaceDerivedCache()
        let panel = panel([recording("a"), recording("b")], inputs, cache: cache)
        _ = panel.body
        inputs.context = "Browser · Example page"
        _ = panel.body
        #expect(cache.derives == 2)
        inputs.fraction = 0.25
        _ = panel.body
        #expect(cache.derives == 3)
        _ = panel.body
        #expect(cache.derives == 3)
        inputs.fraction = 0.5
        _ = panel.body
        #expect(cache.derives == 4)
        #expect(cache.statsBuilds == 1)
    }

    @Test func theKeyFollowsTheDayNotTheMoment() {
        let calendar = Calendar.current
        let recordings = [recording("a")]
        func key(_ now: Date, _ sort: ClipSort = .newest, recordings: [Recording]? = nil) -> WorkspaceDerivedCache.Key {
            WorkspaceDerivedCache.key(
                recordings: recordings ?? self.recordings(), details: { _ in ClipDetails() }, exporting: { _ in nil }, sort: sort,
                primary: .standard, query: "", unfolded: [], now: now, calendar: calendar, drawsLivePicture: false)
        }
        _ = recordings
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Self.start)!
        #expect(key(noon) == key(noon.addingTimeInterval(120)))
        #expect(key(noon) != key(noon.addingTimeInterval(86_400)))
        #expect(key(noon) != key(noon, .oldest))
        #expect(key(noon) != key(noon, recordings: []))
    }

    private func recordings() -> [Recording] { [recording("a")] }

    @Test func aClipsAppsArrivingRunOnePassAndMakeNewSearchText() {
        var apps: [String] = []
        let cache = WorkspaceDerivedCache()
        let panel = WorkspacePanel(
            capture: CaptureState(phase: .saving), recordings: [recording("a"), recording("b")],
            details: { _ in ClipDetails(context: "Notes · Draft", apps: apps) }, update: nil, settings: MenuSettings(),
            initial: WorkspacePanel.Initial(query: "browser"), cache: cache, now: Self.start)
        #expect(panel.derived().visible.isEmpty)
        #expect(cache.derives == 1 && cache.bases == 1)
        // The same line, and now the apps: a different stamp, so the search text is made again.
        apps = ["Notes", "Browser"]
        #expect(panel.derived().visible.count == 2)
        #expect(cache.derives == 2 && cache.bases == 2)
        _ = panel.derived()
        #expect(cache.derives == 2 && cache.bases == 2)
    }

    @Test func theCacheCountsOnlyDifferentKeys() {
        let cache = WorkspaceDerivedCache()
        let key = WorkspaceDerivedCache.key(
            recordings: [], details: { _ in ClipDetails() }, exporting: { _ in nil }, sort: .newest, primary: .standard,
            query: "", unfolded: [], now: Self.start, calendar: .current, drawsLivePicture: false)
        let empty = WorkspaceDerivedCache.Value(sections: [], visible: [], summary: nil, visibleIDs: [], sectionIDs: [])
        _ = cache.value(for: key) { empty }
        _ = cache.value(for: key) { empty }
        #expect(cache.derives == 1)
        var other = key
        other.query = "x"
        _ = cache.value(for: other) { empty }
        _ = cache.value(for: key) { empty }
        #expect(cache.derives == 3)
    }

    // MARK: One claim redraws the two cards it touches

    @Test func aClaimInvalidatesOnlyTheGainerAndTheLoser() async {
        let focus = PlaybackFocus()
        let (a, b, c) = (recording("a").id, recording("b").id, recording("c").id)
        final class Fired: @unchecked Sendable { var owners: Set<String> = [] }
        let fired = Fired()
        func watch(_ owner: PlaybackFocusState.Owner, _ name: String) {
            withObservationTracking { _ = focus.holds(owner) } onChange: { fired.owners.insert(name) }
        }
        watch(.card(a), "a")
        watch(.card(b), "b")
        watch(.card(c), "c")
        focus.claim(.card(a))
        #expect(fired.owners == ["a"])
        watch(.card(a), "a")
        watch(.card(c), "c")
        fired.owners = []
        focus.claim(.card(b))
        // `b` was already watched and fired once; a loses, b gains; c is untouched.
        #expect(fired.owners.contains("a") && fired.owners.contains("b") && !fired.owners.contains("c"))
        #expect(focus.holds(.card(b)) && !focus.holds(.card(a)))
        focus.stopCards()
        #expect(!focus.holds(.card(b)))
    }

    // MARK: A player only when asked

    private func host<V: View>(_ view: V) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 700), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.frame(width: 400, height: 700))
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    @Test func aSelectedClipWithACopyMakesNoPlayerUntilPlay() async {
        let url = URL(fileURLWithPath: "/made-up/copy.mp4")
        let kind = RecordingLibrary.Copy.Kind.share(speed: .x60, height: RecordingLibrary.Copy.Kind.standardHeight)
        let rec = recording("a", playable: [kind])
        let clip = Clip(recording: rec, details: ClipDetails(context: "Notes · Draft"))
        let before = InspectorPlayerModel.liveCount
        let focus = PlaybackFocus()
        let window = host(
            ClipInspector(
                clip: clip, playback: ClipPlayback(url: url, kind: kind), speed: .x60, actions: MenuActions(), now: Self.start,
                calendar: .current).environment(focus))
        window.contentView?.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(200))
        #expect(InspectorPlayerModel.liveCount == before)
        window.close()
    }

    @Test func aCardPressWithTheInspectorOpenLeavesExactlyOnePlayer() {
        // The card's button makes its player the way `CardPlayOverlay.press` does; the
        // inspector (above) has made none, so the file has one player.
        let url = URL(fileURLWithPath: "/made-up/copy.mp4")
        let before = InspectorPlayerModel.liveCount
        let card = InspectorPlayerModel(url: url)
        #expect(InspectorPlayerModel.liveCount == before + 1)
        card.tearDown()
        card.tearDown()
        #expect(InspectorPlayerModel.liveCount == before)
    }

    @Test func theCopysLengthComesFromTheFramesAndTheSpeed() {
        let kind = RecordingLibrary.Copy.Kind.share(speed: .x60, height: RecordingLibrary.Copy.Kind.standardHeight)
        // 600 frames at 60x, 60 fps: ten seconds.
        #expect(kind.seconds(masterFrames: 600) == 10)
        let model = InspectorPlayerModel(url: URL(fileURLWithPath: "/made-up/copy.mp4"), knownLength: 10)
        #expect(model.length == 10)
        model.tearDown()
    }

    @Test func aPausedPlayerIsReleasedOnlyWithThePointerElsewhere() {
        #expect(PlayerIdle.shouldRelease(hasPlayer: true, isPlaying: false, pointerOver: false))
        #expect(!PlayerIdle.shouldRelease(hasPlayer: true, isPlaying: true, pointerOver: false))
        #expect(!PlayerIdle.shouldRelease(hasPlayer: true, isPlaying: false, pointerOver: true))
        #expect(!PlayerIdle.shouldRelease(hasPlayer: false, isPlaying: false, pointerOver: false))
        #expect(PlayerIdle.releaseAfter == .seconds(30))
    }
}
