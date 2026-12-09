import Foundation
import Observation
import Testing
@testable import OneHertzUI

/// Where the app shows: the Dock, the menu bar or both, from made-up defaults.
@MainActor
@Suite struct PresenceTests {
    private func scratchDefaults() -> UserDefaults {
        UserDefaults(suiteName: "presence-tests-\(UUID().uuidString)")!
    }

    @Test func theMenuBarAloneIsTheDefault() {
        let presence = Presence(defaults: scratchDefaults())
        #expect(!presence.showsInDock)
        #expect(presence.showsInMenuBar)
        #expect(RecorderModel(defaults: scratchDefaults()).presence == Presence())
    }

    @Test func choicesAreKeptBetweenLaunches() {
        let defaults = scratchDefaults()
        let first = RecorderModel(root: URL(fileURLWithPath: "/made-up/library"), defaults: defaults)
        first.setShowsInDock(true)
        first.setShowsInMenuBar(false)
        let second = RecorderModel(root: URL(fileURLWithPath: "/made-up/library"), defaults: defaults)
        #expect(second.presence.showsInDock)
        #expect(!second.presence.showsInMenuBar)
        #expect(second.settings.presence == second.presence)
    }

    @Test func theLastOneOnCannotBeTurnedOff() {
        var presence = Presence()
        presence.setMenuBar(false)
        #expect(presence.showsInMenuBar)
        #expect(presence.menuBarIsLocked && !presence.dockIsLocked)
        presence.setDock(true)
        presence.setMenuBar(false)
        #expect(presence.dockIsLocked)
        presence.setDock(false)
        #expect(presence.showsInDock)
        presence.setMenuBar(true)
        presence.setDock(false)
        #expect(presence.hasLockedOne)
        #expect(presence == Presence())
    }

    @Test func aModelRefusesTheLastOneAndTellsTheApp() {
        let model = RecorderModel(defaults: scratchDefaults())
        var changes = 0
        model.onPresenceChange = { changes += 1 }
        model.setShowsInMenuBar(false)
        #expect(changes == 0)
        model.setShowsInDock(true)
        model.setShowsInMenuBar(false)
        model.setShowsInDock(false)
        #expect(changes == 2)
        #expect(model.presence == Presence(showsInDock: true, showsInMenuBar: false))
    }

    @Test func savedDefaultsWithNeitherOnFallBackToTheMenuBar() {
        let defaults = scratchDefaults()
        defaults.set(false, forKey: Presence.dockKey)
        defaults.set(false, forKey: Presence.menuBarKey)
        #expect(Presence(defaults: defaults) == Presence())
    }

    @Test func theEnvironmentShowsTheDockForALaunchWithoutSavingIt() {
        let defaults = scratchDefaults()
        let presence = Presence(defaults: defaults)
        #expect(presence.dockIsShown(environment: [Presence.dockEnvironmentKey: "1"]))
        #expect(!presence.dockIsShown(environment: [:]))
        #expect(!presence.dockIsShown(environment: [Presence.dockEnvironmentKey: "0"]))
        #expect(!presence.showsInDock)
        let model = RecorderModel(defaults: defaults)
        #expect(defaults.object(forKey: Presence.dockKey) == nil)
        #expect(!model.presence.showsInDock)
    }

    @Test func thePreferencesListBothAndTheReasonForALockedOne() {
        let both = MenuSettings(presence: Presence(showsInDock: true, showsInMenuBar: true)).labels
        #expect(both.contains("[x] Show in Dock"))
        #expect(both.contains("[x] Show in menu bar"))
        #expect(!both.contains { $0.contains(Presence.lastOneNote) })
        let alone = MenuSettings().labels
        #expect(alone.contains("[ ] Show in Dock"))
        #expect(alone.contains("[x] Show in menu bar (locked)"))
        #expect(alone.contains("  note: \(Presence.lastOneNote)"))
    }

    /// `MenuBarExtra(isInserted:)` sets its binding on every update. A setter that told
    /// Observation of a change when nothing changed made the app's scene update without
    /// end: the app hung on the first click of "Show in Dock" (2026-12-09).
    @Test func settingWhatIsAlreadySetTellsNoObserver() {
        let model = RecorderModel(root: URL(fileURLWithPath: "/made-up/library"), defaults: scratchDefaults())
        nonisolated(unsafe) var changes = 0
        withObservationTracking { _ = model.presence } onChange: { changes += 1 }
        model.setShowsInMenuBar(true)
        model.setShowsInDock(false)
        model.setShowsInMenuBar(false)
        #expect(changes == 0)
        model.setShowsInDock(true)
        #expect(changes == 1)
    }
}
