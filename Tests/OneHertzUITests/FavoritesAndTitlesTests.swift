import Foundation
import SwiftUI
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// The Favorites scope, marking a favorite, the title field and the words for them. Made-up
/// recordings and, for the wired actions, a scratch library under the temporary directory.
@MainActor
@Suite struct FavoritesAndTitlesTests {
    private static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let calendar = Calendar(identifier: .gregorian)

    private func recording(
        _ name: String, seconds: Double = 600, notes: ClipNotes? = nil, live: Bool = false
    ) -> Recording {
        Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")),
            summary: live ? nil : ScreenRecorder.Summary(frames: Int(seconds), repeatedFrames: 0, droppedFrames: 0, seconds: seconds, bytes: 1000),
            bytes: 1000, isInProgress: live, playable: [], created: Self.start).with(notes: notes)
    }

    private func panel(
        _ recordings: [Recording], scope: LibraryScope = .all, query: String = "", selected: [Recording.ID] = [],
        layout: ClipLayout = .grid, cache: WorkspaceDerivedCache = WorkspaceDerivedCache(), failure: String? = nil
    ) -> WorkspacePanel {
        var settings = MenuSettings()
        settings.layout = layout
        return WorkspacePanel(
            capture: CaptureState(phase: .saving), recordings: recordings,
            details: { _ in ClipDetails(context: "Notes · Draft") }, update: nil, settings: settings,
            initial: WorkspacePanel.Initial(selectedSeveral: selected, query: query, scope: scope),
            cache: cache, notesFailure: failure, now: Self.start)
    }

    private var library: [Recording] {
        [
            recording("a", notes: ClipNotes(title: "Menu bar pass", favorite: true)),
            recording("b", notes: ClipNotes(favorite: true)),
            recording("c"),
            recording("d", notes: ClipNotes(title: "Only a title")),
        ]
    }

    private func names(_ panel: WorkspacePanel) -> [String] { panel.visible.map(\.recording.name).sorted() }

    // MARK: The scope

    @Test func theFavoritesScopeListsOnlyFavoritesAndTheSidebarCountsThem() {
        let all = panel(library)
        let favorites = panel(library, scope: .favorites)
        #expect(names(all) == ["a", "b", "c", "d"])
        #expect(names(favorites) == ["a", "b"])
        #expect(LibraryScope.fixed == [.all, .favorites, .madeVideos])
        let side = favorites.labels.joined(separator: "\n")
        #expect(side.contains("[Favorites] 2 (help:"))
        #expect(side.contains("All Clips 4") && side.contains("Made Videos 0"))
        #expect(side.contains("header: FAVORITES · 2 clips"))
        #expect(favorites.summary?.hasPrefix("2 clips") == true)
    }

    @Test func aFilterTypedInFavoritesStaysAndNarrowsAndFromMadeVideosItJumps() {
        let favorites = panel(library, scope: .favorites, query: "menu")
        #expect(names(favorites) == ["a"])
        #expect(favorites.labels.contains { $0.hasPrefix("header: FAVORITES") })
        #expect(favorites.summary?.hasPrefix("1 of 2 clips") == true)
        // A title with no favorite mark is not found from Favorites.
        #expect(names(panel(library, scope: .favorites, query: "only a title")).isEmpty)
        #expect(names(panel(library, scope: .all, query: "only a title")) == ["d"])
    }

    @Test func aScopeChangeIsOneFilterPassAndNoNewBaseAndTheSelectionStays() {
        let cache = WorkspaceDerivedCache()
        let panel = panel(library, cache: cache)
        _ = panel.body
        #expect(cache.derives == 1 && cache.bases == 1)
        let none = WorkspaceSelection(nil)
        let narrowed = panel.derived(query: "", unfolded: [], selection: none, scope: .favorites)
        #expect(cache.derives == 2 && cache.bases == 1)
        #expect(narrowed.visible.count == 2 && narrowed.selected == nil && narrowed.several == nil)
        // A word inside it is one pass more, still no new Base.
        _ = panel.derived(query: "menu", unfolded: [], selection: none, scope: .favorites)
        #expect(cache.derives == 3 && cache.bases == 1)
        _ = panel.derived(query: "menu", unfolded: [], selection: none, scope: .favorites)
        #expect(cache.derives == 3)
    }

    @Test func theFavoritesScopeHasItsOwnEmptyStates() {
        let none = panel([recording("a"), recording("b")], scope: .favorites).labels
        #expect(none.contains("header: FAVORITES"))
        #expect(none.contains { $0.hasPrefix("empty: No favorites yet / ") && $0.contains("Mark as Favorite") })
        let some = panel(library, scope: .favorites, query: "zzz").labels
        #expect(some.contains { $0.hasPrefix("empty: No clips match for \"zzz\"") })
        #expect(!some.contains { $0.contains("No favorites yet") })
    }

    // MARK: Escape and the labels

    @Test func escapeLetsTheTitleFieldGoFirstAndOnlyThat() {
        typealias Action = WorkspacePanel.EscapeAction
        #expect(Action.choose(showsPreferences: true, searchFocused: true, hasChips: true, titleFocused: true) == .titleField)
        #expect(Action.choose(showsPreferences: false, searchFocused: false, titleFocused: true) == .titleField)
        #expect(Action.choose(showsPreferences: true, searchFocused: false, titleFocused: false) == .closePreferences)
        #expect(Action.choose(showsPreferences: false, searchFocused: false) == .clearSelection)
    }

    private func clip(_ recording: Recording) -> Clip {
        Clip(recording: recording, details: ClipDetails(context: "Notes · Draft"), export: nil)
    }

    private func inspector(_ recording: Recording, failure: String? = nil) -> String {
        ClipInspector.labels(
            clip: clip(recording), playback: .none, speed: .x120, now: Self.start, calendar: calendar, notesFailure: failure
        ).joined(separator: "\n")
    }

    @Test func theInspectorSaysTheTitleThePlaceholderAndTheFavoriteButton() {
        let titled = inspector(library[0])
        #expect(titled.contains("title: Menu bar pass"))
        #expect(titled.contains("Title field: \"Menu bar pass\" (placeholder: Notes · Draft;"))
        #expect(titled.contains("button: Favorite [on] (press to remove)"))
        let plain = inspector(library[2])
        #expect(plain.contains("Title field: \"\" (placeholder: Notes · Draft;"))
        #expect(plain.contains("button: Mark as Favorite") && !plain.contains("Favorite [on]"))
        #expect(!plain.contains("warning:"))
        #expect(inspector(library[2], failure: "The change could not be saved").contains("warning: The change could not be saved"))
        let live = inspector(recording("live", live: true))
        #expect(live.contains("(disabled)") && !live.contains("Favorite"))
    }

    @Test func theSeveralClipsButtonHasTwoWordings() {
        let mixed = SeveralClips([clip(library[0]), clip(library[2]), clip(library[3])])
        #expect(mixed.favoriteTitle == "Mark 3 as Favorites")
        let all = SeveralClips([clip(library[0]), clip(library[1])])
        #expect(all.favoriteTitle == "Remove 2 from Favorites")
        let withLive = SeveralClips([clip(library[0]), clip(library[2]), clip(recording("live", live: true))])
        #expect(withLive.favoriteTitle == "Mark 2 as Favorites")
        let labels = SeveralClipsInspector.labels(several: all, speed: .x60, session: nil, now: Self.start, calendar: calendar)
        #expect(labels.contains("button: Remove 2 from Favorites"))
    }

    @Test func theMenuAndTheRowsNameTheFavorite() {
        #expect(WorkspaceClipText.menuLabel(clip(library[2])).contains("Mark as Favorite, Project ("))
        #expect(WorkspaceClipText.menuLabel(clip(library[0])).contains("Remove from Favorites, Project ("))
        #expect(!WorkspaceClipText.menuLabel(clip(recording("live", live: true))).contains("Favorite"))
        let grid = panel(library).labels
        #expect(grid.contains("clip: Menu bar pass [favorite]") && grid.contains("clip: Notes · Draft"))
        let table = panel(library, layout: .list).labels
        #expect(table.contains { $0.hasPrefix("row: Menu bar pass [favorite]") })
        #expect(table.contains { $0.hasPrefix("row: Notes · Draft [favorite]") })
    }

    @Test func aFavoriteOrATitledClipUnderAMinuteIsNotFolded() {
        let short = [
            recording("k", seconds: 20, notes: ClipNotes(favorite: true)), recording("t", seconds: 20, notes: ClipNotes(title: "Menu bar pass")),
            recording("x", seconds: 20), recording("y", seconds: 20),
        ]
        #expect(short.map { clip($0).isBrief } == [false, false, true, true])
        let sections = ClipSection.sections(
            short.map(clip), sort: .newest, now: Self.start, calendar: calendar, foldsShort: true)
        #expect(Set(sections.flatMap(\.folded)) == Set(short[2...].map(\.id)))
    }

    // MARK: Through the model

    private func scratchModel() throws -> RecorderModel {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("onehertz-tests").appendingPathComponent(UUID().uuidString)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        for name in ["2026-01-02_03-04-05", "2026-01-02_04-04-05"] {
            let folder = SessionFolder(url: root.appendingPathComponent(name))
            try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
            try Data([0]).write(to: folder.master, options: .withoutOverwriting)
            let summary = ScreenRecorder.Summary(frames: 60, repeatedFrames: 0, droppedFrames: 0, seconds: 60, bytes: 1)
            try encoder.encode(summary).write(to: folder.summary, options: .withoutOverwriting)
        }
        let suite = "onehertz-tests-\(UUID().uuidString)"
        return RecorderModel(root: root, defaults: try #require(UserDefaults(suiteName: suite)), alerts: NoAlerts())
    }

    @Test func theWiredActionsChangeWhatThePanelSays() throws {
        let model = try scratchModel()
        let actions = MenuActions.wired(to: model, host: .window)
        let first = try #require(model.recordings.first)
        let before = WorkspaceView(model: model).panel.labels
        #expect(before.contains { $0.contains("Favorites 0 (help:") })

        actions.setTitle(first, "Menu bar pass")
        actions.setFavorite([first], true)
        let after = WorkspaceView(model: model).panel.labels
        #expect(after.contains { $0.contains("Favorites 1 (help:") })
        #expect(after.contains("clip: Menu bar pass [favorite]"))

        actions.setTitle(first, nil)
        let reverted = WorkspaceView(model: model).panel.labels
        #expect(!reverted.contains { $0.contains("Menu bar pass") })
        #expect(reverted.contains { $0.hasPrefix("clip: ") && $0.hasSuffix("[favorite]") })
        actions.setFavorite(model.recordings, false)
        #expect(WorkspaceView(model: model).panel.labels.contains { $0.contains("Favorites 0 (help:") })
        #expect(model.notesFailure == nil)
    }
}
