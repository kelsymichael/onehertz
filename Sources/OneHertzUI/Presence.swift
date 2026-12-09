import Foundation

/// Where OneHertz shows: the Dock, the menu bar, or both. At least one is always on, so the
/// app can always be reached. Plain values, so the rule is testable without an app.
package struct Presence: Equatable, Sendable {
    package private(set) var showsInDock: Bool
    package private(set) var showsInMenuBar: Bool

    /// The menu bar only, as the app has always been. Neither would leave no way in: the
    /// menu bar wins.
    package init(showsInDock: Bool = false, showsInMenuBar: Bool = true) {
        self.showsInDock = showsInDock
        self.showsInMenuBar = showsInMenuBar || !showsInDock
    }

    package static let dockKey = "showsInDock"
    package static let menuBarKey = "showsInMenuBar"
    /// Set to 1 to show the Dock icon for that launch without changing the setting.
    package static let dockEnvironmentKey = "ONEHERTZ_SHOW_IN_DOCK"

    package static let dockTitle = "Show in Dock"
    package static let menuBarTitle = "Show in menu bar"
    package static let lastOneNote = "OneHertz has to show in the Dock or the menu bar, so the last one stays on."

    package init(defaults: UserDefaults) {
        self.init(
            showsInDock: defaults.object(forKey: Self.dockKey) as? Bool ?? false,
            showsInMenuBar: defaults.object(forKey: Self.menuBarKey) as? Bool ?? true)
    }

    package func save(to defaults: UserDefaults) {
        defaults.set(showsInDock, forKey: Self.dockKey)
        defaults.set(showsInMenuBar, forKey: Self.menuBarKey)
    }

    /// Whether the last one is on, so its checkbox cannot be turned off.
    package var dockIsLocked: Bool { showsInDock && !showsInMenuBar }
    package var menuBarIsLocked: Bool { showsInMenuBar && !showsInDock }
    package var hasLockedOne: Bool { dockIsLocked || menuBarIsLocked }

    /// Turning off the last one that is on does nothing.
    package mutating func setDock(_ on: Bool) {
        guard on || showsInMenuBar else { return }
        showsInDock = on
    }

    package mutating func setMenuBar(_ on: Bool) {
        guard on || showsInDock else { return }
        showsInMenuBar = on
    }

    /// Whether the environment forces the Dock icon for this launch.
    package static func environmentForcesDock(_ environment: [String: String]) -> Bool {
        environment[dockEnvironmentKey] == "1"
    }

    /// The Dock icon as shown: the setting, or the environment's override. The override is
    /// never written to the setting.
    package func dockIsShown(environment: [String: String]) -> Bool {
        showsInDock || Self.environmentForcesDock(environment)
    }
}
