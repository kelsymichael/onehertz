import Foundation
import SwiftUI
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// Projects in the window: the scope, the sidebar's section, the pickers, the sheet and the
/// model's changes through `MenuActions.wired`. Made-up recordings; the model on a scratch
/// library under the temporary directory.
@MainActor
@Suite struct ProjectsTests {
    private static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let calendar = Calendar(identifier: .gregorian)
    private let menuBar = ProjectList.Project(id: "p-menu", name: "Menu bar", colour: .green)
    private let website = ProjectList.Project(id: "p-web", name: "Website", colour: .purple)
    private var projects: [ProjectList.Project] { [menuBar, website] }

    private func recording(_ name: String, project: String? = nil, live: Bool = false) -> Recording {
        Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")),
            summary: live ? nil : ScreenRecorder.Summary(frames: 600, repeatedFrames: 0, droppedFrames: 0, seconds: 600, bytes: 1000),
            bytes: 1000, isInProgress: live, playable: [], created: Self.start
        ).with(notes: project.map { ClipNotes(project: $0) })
    }

    private var library: [Recording] {
        [recording("a", project: "p-menu"), recording("b", project: "p-menu"), recording("c", project: "p-web"), recording("d"), recording("e", project: "gone")]
    }

    private func panel(
        _ recordings: [Recording], projects: [ProjectList.Project]? = nil, scope: LibraryScope = .all, query: String = "",
        selected: [Recording.ID] = [], layout: ClipLayout = .grid, cache: WorkspaceDerivedCache = WorkspaceDerivedCache()
    ) -> WorkspacePanel {
        var settings = MenuSettings()
        settings.layout = layout
        return WorkspacePanel(
            capture: CaptureState(phase: .saving), recordings: recordings,
            details: { _ in ClipDetails(context: "Notes · Draft") }, update: nil, settings: settings,
            initial: WorkspacePanel.Initial(selectedSeveral: selected, query: query, scope: scope),
            cache: cache, projects: projects ?? self.projects, now: Self.start)
    }

    private func names(_ panel: WorkspacePanel) -> [String] { panel.visible.map(\.recording.name).sorted() }

    private func clip(_ recording: Recording) -> Clip {
        Clip(recording: recording, details: ClipDetails(context: "Notes · Draft"), export: nil)
    }

    // MARK: The scope

    @Test func aProjectScopeListsOnlyItsClipsAndTheSidebarCountsThem() {
        let scoped = panel(library, scope: .project("p-menu"))
        #expect(names(scoped) == ["a", "b"])
        #expect(names(panel(library)) == ["a", "b", "c", "d", "e"])
        let text = scoped.labels.joined(separator: "\n")
        #expect(text.contains("header: MENU BAR · 2 clips"))
        #expect(text.contains("[Menu bar] 2 (dot: Green;") && text.contains("  Website 1 (dot: Purple;"))
        #expect(scoped.summary?.hasPrefix("2 clips") == true)
    }

    @Test func aFilterTypedInsideAProjectStaysAndNarrows() {
        let inside = panel(library, scope: .project("p-menu"), query: "a")
        #expect(inside.labels.contains { $0.hasPrefix("header: MENU BAR") })
        // "Notes · Draft" matches every clip; the project still holds only its own.
        #expect(names(panel(library, scope: .project("p-web"), query: "draft")) == ["c"])
        #expect(names(panel(library, scope: .project("p-web"), query: "zzz")).isEmpty)
    }

    @Test func aScopeChangeIsOneFilterPassAndNoNewBaseAndTheSelectionIsNone() {
        let cache = WorkspaceDerivedCache()
        let panel = panel(library, cache: cache)
        _ = panel.body
        #expect(cache.derives == 1 && cache.bases == 1)
        let narrowed = panel.derived(query: "", unfolded: [], selection: WorkspaceSelection(nil), scope: .project("p-menu"))
        #expect(cache.derives == 2 && cache.bases == 1)
        #expect(narrowed.visible.count == 2 && narrowed.selected == nil && narrowed.several == nil)
        _ = panel.derived(query: "", unfolded: [], selection: WorkspaceSelection(nil), scope: .project("p-menu"))
        #expect(cache.derives == 2)
    }

    @Test func aRemovedProjectsScopeFallsBackToAllClipsAndItsClipsShowNoMark() {
        let after = panel(library, projects: [website], scope: .project("p-menu"))
        #expect(names(after) == ["a", "b", "c", "d", "e"])
        let text = after.labels.joined(separator: "\n")
        #expect(text.contains("[All Clips] 5") && text.contains("header: CLIPS"))
        #expect(!text.contains("[project: Menu bar]") && text.contains("[project: Website]"))
        #expect(after.labels.contains { $0 == "clip: Notes · Draft" })
        // "gone" names no project on the list: no mark either.
        #expect(ProjectText.project(of: library[4], in: projects) == nil)
    }

    @Test func anEmptyProjectSaysSoAndHowToFillIt() {
        let empty = panel(library, projects: [menuBar, website, ProjectList.Project(id: "p-new", name: "Experiments", colour: .orange)], scope: .project("p-new")).labels
        #expect(empty.contains("header: EXPERIMENTS"))
        #expect(empty.contains { $0.hasPrefix("empty: No clips in this project yet / ") && $0.contains("Project menu") && $0.contains("right-click") })
    }

    // MARK: Words

    @Test func theSidebarSaysTheProjectsWithZeroOneAndSeveral() {
        func side(_ list: [ProjectList.Project]) -> [String] {
            WorkspaceSidebar.labels(
                scope: .all, clipCount: 5, videoCount: 0, footprint: LibraryFootprint(), update: nil, settings: MenuSettings(),
                showsPreferences: false, projects: list, projectCounts: ProjectText.counts(library, in: list))
        }
        let none = side([])
        #expect(none.contains("heading: Projects (button: +, help: New Project…)"))
        #expect(!none.contains { $0.contains("dot:") })
        let one = side([menuBar])
        #expect(one.filter { $0.contains("dot:") }.count == 1)
        #expect(one.contains { $0.hasPrefix("  Menu bar 2 (dot: Green; right-click: Rename…, Colour (Blue, Purple, Pink, Red, Orange, Green [on], Grey), Remove Project (asks first:") })
        let several = side(projects)
        #expect(several.filter { $0.contains("dot:") }.count == 2)
        #expect(several.contains { $0.hasPrefix("  Website 1 (dot: Purple;") })
        #expect(several.firstIndex { $0.hasPrefix("  Menu bar") }! < several.firstIndex { $0.hasPrefix("  Website") }!)
        // The section sits under the fixed rows and above the footprint.
        #expect(several.firstIndex { $0.hasPrefix("heading: Projects") }! < several.firstIndex { $0.hasPrefix("footprint:") }!)
    }

    @Test func theInspectorAndSeveralClipsPickersNameTheProject() {
        func inspector(_ recording: Recording) -> String {
            ClipInspector.labels(clip: clip(recording), playback: .none, speed: .x120, now: Self.start, calendar: calendar, projects: projects)
                .joined(separator: "\n")
        }
        #expect(inspector(library[0]).contains("Project menu: Menu bar (choices: None, Menu bar [on], Website, New Project…)"))
        #expect(inspector(library[3]).contains("Project menu: None (choices: None [on], Menu bar, Website, New Project…)"))
        #expect(inspector(library[4]).contains("Project menu: None ("))
        #expect(inspector(recording("live", live: true)).contains("Project menu: None") && inspector(recording("live", live: true)).contains("(disabled)"))
        func several(_ items: [Recording]) -> String {
            SeveralClipsInspector.labels(
                several: SeveralClips(items.map(clip)), speed: .x60, session: nil, now: Self.start, calendar: calendar, projects: projects
            ).joined(separator: "\n")
        }
        #expect(several([library[0], library[1]]).contains("Project menu: Menu bar ("))
        #expect(several([library[0], library[2]]).contains("Project menu: Mixed ("))
        #expect(several([library[3], library[4]]).contains("Project menu: None ("))
    }

    @Test func theRightClickMenuAndTheRowsCarryTheProject() {
        #expect(WorkspaceClipText.menuLabel(clip(library[0]), projects: projects)
            .contains("Mark as Favorite, Project (None, Menu bar [on], Website, New Project…), Copy File Path"))
        #expect(!WorkspaceClipText.menuLabel(clip(recording("live", live: true)), projects: projects).contains("Project"))
        let grid = panel(library).labels
        #expect(grid.contains("clip: Notes · Draft [project: Menu bar]"))
        #expect(grid.contains { $0.hasPrefix("  right-click:") && $0.contains("Project (") })
        let table = panel(library, layout: .list).labels
        #expect(table.contains { $0.hasPrefix("row: Notes · Draft [project: Website]") })
    }

    // MARK: The sheet and Escape

    @Test func theSheetsConfirmButtonIsOffForABlankName() {
        #expect(!ProjectSheet.canConfirm(name: ""))
        #expect(!ProjectSheet.canConfirm(name: "  \n "))
        #expect(ProjectSheet.canConfirm(name: " Q1 Design Sprint "))
        let blank = ProjectSheet.labels(mode: .new).joined(separator: "\n")
        #expect(blank.contains("button: Create Project (Return) (disabled)"))
        #expect(blank.contains("placeholder: e.g. Q1 Design Sprint") && blank.contains("Blue [on]"))
        #expect(blank.contains("Blue [on], Purple, Pink, Red, Orange, Green, Grey"))
        let filled = ProjectSheet.labels(mode: .new, name: "Website", colour: .pink).joined(separator: "\n")
        #expect(filled.contains("button: Create Project (Return)") && !filled.contains("(disabled)") && filled.contains("Pink [on]"))
        let edit = ProjectSheet.labels(mode: .edit(website)).joined(separator: "\n")
        #expect(edit.contains("title: Rename Project") && edit.contains("\"Website\"") && edit.contains("button: Save (Return)") && edit.contains("Purple [on]"))
    }

    @Test func escapeDoesNothingElseWhileTheSheetIsUp() {
        typealias Action = WorkspacePanel.EscapeAction
        #expect(Action.choose(showsPreferences: true, searchFocused: true, hasChips: true, titleFocused: true, sheetIsUp: true) == .sheet)
        #expect(Action.choose(showsPreferences: false, searchFocused: false, sheetIsUp: true) == .sheet)
        #expect(Action.choose(showsPreferences: false, searchFocused: false) == .clearSelection)
        #expect(Action.choose(showsPreferences: false, searchFocused: false, titleFocused: true) == .titleField)
    }

    // MARK: The model, through the wired actions

    private func scratchLibrary() throws -> URL {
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
        return root
    }

    @Test func wiredProjectActionsChangeWhatThePanelSays() throws {
        let root = try scratchLibrary()
        let suite = "onehertz-tests-\(UUID().uuidString)"
        let model = RecorderModel(root: root, defaults: try #require(UserDefaults(suiteName: suite)), alerts: NoAlerts())
        let actions = MenuActions.wired(to: model, host: .window)
        func labels(_ scope: LibraryScope = .all) -> [String] {
            WorkspacePanel(
                capture: CaptureState(phase: .saving), recordings: model.recordings, update: nil, settings: MenuSettings(),
                initial: WorkspacePanel.Initial(scope: scope), projects: model.projects.projects, now: Self.start
            ).labels
        }
        #expect(labels().contains("heading: Projects (button: +, help: New Project…)"))

        let id = try #require(actions.newProject("  Website  ", .pink))
        #expect(actions.newProject("   ", .red) == nil)
        #expect(labels().contains { $0.hasPrefix("  Website 0 (dot: Pink;") })

        actions.setProject(model.recordings, id)
        var text = labels(.project(id)).joined(separator: "\n")
        #expect(text.contains("[Website] 2 (dot: Pink;") && text.contains("header: WEBSITE · 2 clips"))

        actions.renameProject(id, "Site")
        actions.recolourProject(id, .blue)
        text = labels(.project(id)).joined(separator: "\n")
        #expect(text.contains("[Site] 2 (dot: Blue;"))

        actions.removeProject(id)
        text = labels(.project(id)).joined(separator: "\n")
        #expect(!text.contains("dot:") && text.contains("[All Clips] 2") && text.contains("header: CLIPS"))
        #expect(model.recordings.allSatisfy { $0.notes?.project == id })
    }
}
