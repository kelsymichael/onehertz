import AppKit
import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// ⌘R, ⌘, and ⌘Q are bound once, at panel level, in every state of the window. A key bound
/// twice on screen fires neither or the wrong one.
@MainActor
@Suite struct WorkspaceShortcutTests {
    private func panel(layout: WorkspaceLayout, preferences: Bool) -> WorkspacePanel {
        WorkspacePanel(
            capture: CaptureState(phase: .ready), recordings: [], update: nil, settings: MenuSettings(), layout: layout,
            initial: .init(showsPreferences: preferences))
    }

    @Test func eachShortcutAppearsOncePerScene() {
        let scenes: [(String, WorkspaceLayout, Bool)] = [
            ("all columns", WorkspaceLayout(), false),
            ("inspector hidden", WorkspaceLayout(showsSidebar: true, showsInspector: false), false),
            ("sidebar hidden", WorkspaceLayout(showsSidebar: false, showsInspector: true), false),
            ("preferences open", WorkspaceLayout(), true),
        ]
        for (name, layout, preferences) in scenes {
            let labels = panel(layout: layout, preferences: preferences).labels
            let bound = labels.filter { $0.hasPrefix("shortcut:") }
            for keys in ["⌘R", "⌘,", "⌘Q"] {
                #expect(bound.filter { $0.contains(keys) }.count == 1, "\(keys) in \(name)")
            }
            // Preferences in the window does not offer its own ⌘Q.
            if preferences { #expect(!labels.contains { $0.hasPrefix("button: Quit OneHertz") && $0.contains("⌘Q") }, "\(name)") }
        }
    }

    @Test func theMenuPanelKeepsItsOwnQuitShortcut() {
        #expect(PreferencesPane.labels(update: nil, settings: MenuSettings()).contains("button: Quit OneHertz (⌘Q)"))
        #expect(!PreferencesPane.labels(update: nil, settings: MenuSettings(), bindsShortcuts: false).contains { $0.contains("⌘Q") })
    }

    @Test func escapeClosesPreferencesThenTheFilterThenTheSelection() {
        typealias Action = WorkspacePanel.EscapeAction
        #expect(Action.choose(showsPreferences: true, searchFocused: true) == .closePreferences)
        #expect(Action.choose(showsPreferences: true, searchFocused: false) == .closePreferences)
        #expect(Action.choose(showsPreferences: false, searchFocused: true) == .filterField)
        #expect(Action.choose(showsPreferences: false, searchFocused: false) == .clearSelection)
        // Chips on: Escape outside the field takes them off before the selection.
        #expect(Action.choose(showsPreferences: false, searchFocused: false, hasChips: true) == .clearFilters)
        #expect(Action.choose(showsPreferences: false, searchFocused: true, hasChips: true) == .filterField)
        #expect(Action.choose(showsPreferences: true, searchFocused: false, hasChips: true) == .closePreferences)
        // The title field being edited comes first, and is the only thing Escape then does.
        #expect(Action.choose(showsPreferences: true, searchFocused: true, hasChips: true, titleFocused: true) == .titleField)
        #expect(Action.choose(showsPreferences: false, searchFocused: false, titleFocused: true) == .titleField)
        // Over the made videos no field or chip shows: Escape clears nothing a person cannot
        // see, whatever is still on or still counts as focused. Preferences still close.
        #expect(Action.choose(showsPreferences: false, searchFocused: false, hasChips: true, filterShows: false) == .clearSelection)
        #expect(Action.choose(showsPreferences: false, searchFocused: true, hasChips: true, filterShows: false) == .clearSelection)
        #expect(Action.choose(showsPreferences: true, searchFocused: true, hasChips: true, filterShows: false) == .closePreferences)
    }

    /// A key runs what was set last, whichever pass the button that sent it was made in.
    @Test func aKeyRunsTheNewestHandler() {
        let keys = WorkspaceKeys()
        var seen: [String] = []
        keys.handle = { seen.append("first \($0)") }
        let pressFromAnEarlierPass = { keys.press(.sidebar) }
        keys.handle = { seen.append("second \($0)") }
        pressFromAnEarlierPass()
        #expect(seen == ["second sidebar"])
    }

    /// In the running window a shortcut ran a button's action from an earlier pass, with
    /// that pass's values (research/2026-12-09/stale-shortcuts). So in the window's files
    /// every button with a shortcut only names its key, and nothing else reads `handle`.
    @Test func everyShortcutInTheWindowOnlyNamesItsKey() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/OneHertzUI")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix("Workspace") && $0.hasSuffix(".swift") }.sorted()
        var bound = 0
        for name in names {
            let text = try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
            let lines = text.components(separatedBy: "\n")
            for (index, line) in lines.enumerated() where line.contains(".keyboardShortcut(") {
                bound += 1
                // The button is within the ten lines above (the toolbar's has a long label).
                let above = lines[max(0, index - 10)..<index].joined(separator: "\n")
                #expect(above.contains("keys.press("), "\(name):\(index + 1)")
            }
            if name != "WorkspaceKeys.swift" && name != "WorkspacePanel.swift" { #expect(!text.contains("keys.handle"), "\(name)") }
        }
        // The toolbar's toggles (one line for both), ⌘F, ⌘R, ⌘, and ⌘Q, and the one line that binds ⌘1 to ⌘9.
        #expect(bound == 6)
    }

    /// ⌘1 to ⌘3 are the library's fixed rows and ⌘4 on the projects in list order, nine
    /// places at most; each row's help names its key and each is listed once.
    @Test func theNumberKeysGoToTheLibrarysRowsThenTheProjects() {
        let projects = (1...8).map { ProjectList.Project(id: "p\($0)", name: "Project \($0)", colour: .blue) }
        #expect(LibraryScope.places(projects: []) == [.all, .favorites, .madeVideos])
        let places = LibraryScope.places(projects: projects)
        #expect(places.count == 9 && places[3] == .project("p1") && places[8] == .project("p6"))
        #expect(LibraryScope.all.help(in: projects) == "Every recording, by day (⌘1)")
        #expect(LibraryScope.madeVideos.keys(in: projects) == "⌘3")
        #expect(LibraryScope.project("p6").keys(in: projects) == "⌘9")
        // Past the ninth place a project has no key, and its help says nothing of one.
        #expect(LibraryScope.project("p7").keys(in: projects) == nil)
        #expect(LibraryScope.project("p7").help(in: projects) == LibraryScope.project("p7").help)
        let bound = WorkspacePanel.shortcutLabels(canToggle: true, projects: Array(projects.prefix(2)))
        #expect(bound.suffix(5) == ["shortcut: ⌘1 All Clips", "shortcut: ⌘2 Favorites", "shortcut: ⌘3 Made Videos", "shortcut: ⌘4 Project 1", "shortcut: ⌘5 Project 2"])
        for number in 1...5 { #expect(bound.filter { $0.contains("⌘\(number) ") }.count == 1) }
    }

    /// A number key goes to its place and leaves open Preferences open: Escape, ⌘, and the
    /// pane's own button are what close them.
    @Test func aNumberKeyNeverClosesPreferences() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/OneHertzUI/WorkspacePanel.swift")
        let text = try String(contentsOf: file, encoding: .utf8)
        let parts = text.components(separatedBy: "case .place(let number):")
        #expect(parts.count == 2)
        let handler = try #require(parts.last?.components(separatedBy: "\n    }\n").first)
        #expect(handler.contains("choose(places[number - 1])"))
        #expect(!handler.contains("showsPreferences ="))
    }

    /// Escape is this window's only with no modifier, and not while text is being composed.
    @Test func escapeIsTakenOnlyForThisWindowAndNeverWhileComposing() {
        let escape = EscapeKey.escapeKeyCode
        #expect(EscapeKey.takes(keyCode: escape, modifiers: [], inThisWindow: true, composing: false))
        // Caps lock and the function flag are not modifiers a person holds for a shortcut.
        #expect(EscapeKey.takes(keyCode: escape, modifiers: [.capsLock, .function], inThisWindow: true, composing: false))
        #expect(!EscapeKey.takes(keyCode: escape, modifiers: [], inThisWindow: false, composing: false))
        #expect(!EscapeKey.takes(keyCode: escape, modifiers: [], inThisWindow: true, composing: true))
        #expect(!EscapeKey.takes(keyCode: escape, modifiers: [.command], inThisWindow: true, composing: false))
        #expect(!EscapeKey.takes(keyCode: escape, modifiers: [.option], inThisWindow: true, composing: false))
        #expect(!EscapeKey.takes(keyCode: 36, modifiers: [], inThisWindow: true, composing: false))
    }

    /// The window's own files bind each of these keys in one place only.
    @Test func theWindowBindsEachKeyOnceInTheSource() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/OneHertzUI")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix("Workspace") && $0.hasSuffix(".swift") }
        var text = ""
        for name in names { text += try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) }
        for key in ["\"r\"", "\",\"", "\"q\""] {
            #expect(text.components(separatedBy: ".keyboardShortcut(\(key)").count - 1 == 1, "\(key)")
        }
        // Escape is not a button's shortcut: `EscapeKey` reads it, once.
        #expect(!text.contains(".keyboardShortcut(.escape"))
        #expect(text.components(separatedBy: "EscapeKey { keys.press(.escape) }").count - 1 == 1)
    }
}
