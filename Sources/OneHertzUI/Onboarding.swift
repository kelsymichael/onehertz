import Foundation

/// The first-run window's pages, in order.
package enum OnboardingStep: String, CaseIterable, Sendable {
    case welcome, permissions, setup

    /// Where the page is in the order.
    package var index: Int { Self.allCases.firstIndex(of: self)! }

    package var next: OnboardingStep? {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self), index + 1 < all.count else { return nil }
        return all[index + 1]
    }

    package var previous: OnboardingStep? {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self), index > 0 else { return nil }
        return all[index - 1]
    }

    /// The main button's words.
    package var continueTitle: String {
        switch self {
        case .welcome: "Continue"
        case .permissions: "Continue"
        case .setup: "Open OneHertz"
        }
    }
}

/// Whether macOS lets OneHertz record the screen, as far as the app can tell.
package enum ScreenAccess: Equatable, Sendable {
    /// Not allowed, and macOS has not been asked yet: asking shows its dialog.
    case notAsked
    /// Asked and still not allowed: macOS asks once, so the rest is done in System Settings.
    case waiting
    /// Allowed since this launch began. macOS applies a new grant only to a fresh launch.
    case reopen
    case granted

    /// What macOS reported when the app launched and reports now, and whether it has been
    /// asked before.
    package static func resolve(atLaunch: Bool, now: Bool, asked: Bool) -> ScreenAccess {
        if atLaunch { return .granted }
        if now { return .reopen }
        return asked ? .waiting : .notAsked
    }
}

/// Whether macOS shows OneHertz's notifications.
package enum NotificationAccess: Equatable, Sendable {
    case notAsked, allowed, denied
    /// Not an app bundle (`swift run`, a tool): there is nothing to ask.
    case unavailable
}

/// What the first-run window shows, as plain values.
package struct OnboardingState: Equatable, Sendable {
    package var step: OnboardingStep
    package var screen: ScreenAccess
    package var notifications: NotificationAccess
    /// Whether the app can open itself again (an app bundle).
    package var canReopen: Bool

    package init(
        step: OnboardingStep = .welcome, screen: ScreenAccess = .notAsked,
        notifications: NotificationAccess = .notAsked, canReopen: Bool = true
    ) {
        self.step = step
        self.screen = screen
        self.notifications = notifications
        self.canReopen = canReopen
    }
}

/// When the first-run window opens, and the words on it.
package enum Onboarding {
    package static let doneKey = "onboardingDone"
    package static let stepKey = "onboardingStep"
    package static let askedScreenKey = "askedScreenAccess"
    /// Set to 1 to show the first-run window for that launch whatever has been done.
    package static let environmentKey = "ONEHERTZ_ONBOARDING"

    /// At launch: not for someone who has finished it, and not for someone who was already
    /// recording before it existed (macOS allows the screen and the library holds clips).
    package static func isNeeded(
        done: Bool, hasScreenAccess: Bool, hasRecordings: Bool, environment: [String: String] = [:]
    ) -> Bool {
        if environment[environmentKey] == "1" { return true }
        if done { return false }
        return !(hasScreenAccess && hasRecordings)
    }

    package static let welcomeTitle = "Welcome to OneHertz"
    package static let welcomeLine = "Capture your practice, one frame a second, and watch a day’s work come together in a minute."
    /// What the welcome page's three cards say; `fact` is the card's few characters of proof.
    package static let points: [(symbol: String, title: String, line: String, fact: String)] = [
        ("camera.aperture", "One frame a second",
         "A full-resolution capture each second, encoded straight into one movie. Light enough to leave on all day.",
         "1 Hz"),
        ("forward.fill", "An hour in a minute",
         "Play a recording back at 60× or faster, or export a small video to share.",
         "60×"),
        ("lock.fill", "Stays on this Mac",
         "Recordings are kept in your Movies folder. Nothing is uploaded.",
         "0 uploads"),
    ]

    package static let permissionsTitle = "Two permissions"
    package static let permissionsLine = "macOS asks before an app can do either. Here is what each is for."
    package static let screenTitle = "Screen Recording"
    package static let screenTag = "Required"
    package static let screenLine =
        "OneHertz captures your display once a second. The same permission lets it read the front window’s title, so you can find a clip later. It never records audio or what you type."
    package static let notificationsTitle = "Notifications"
    package static let notificationsTag = "Recommended"
    package static let notificationsLine =
        "If a recording stops on its own, or you leave one paused, OneHertz tells you, so hours do not go unrecorded."
    package static let nothingElse = "OneHertz asks for nothing else: no Accessibility, no Input Monitoring, no camera or microphone."
    package static let later = "You can allow it later: the first recording asks again."

    package static let allowTitle = "Allow…"
    package static let settingsTitle = "Open System Settings"
    package static let reopenTitle = "Quit & Reopen"
    package static let allowedTitle = "Allowed"
    package static let waitingLine =
        "Turn on OneHertz under Privacy & Security › Screen & System Audio Recording. macOS applies it when OneHertz opens again."
    package static let reopenLine = "Allowed. macOS applies it when OneHertz opens again."
    package static let deniedLine = "Turned off in System Settings › Notifications."
    package static let unavailableLine = "Asked for by the installed app."

    package static let setupTitle = "Make it yours"
    package static let setupLead = "One last step. After this, your first recording is one press of Record away."
    package static let setupLine = "All of this is in Preferences (⌘,) whenever you change your mind."
    package static let whereTitle = "Where OneHertz shows"
    package static let menuBarLine = "The recording’s clock, and a panel with your clips."
    package static let dockLine = "An icon like any other app, to bring the window back."
    package static let backTitle = "Back"

    /// What a person reads on a page, in order.
    package static func labels(_ state: OnboardingState, settings: MenuSettings) -> [String] {
        var lines = ["step \(OnboardingStep.allCases.firstIndex(of: state.step)! + 1) of \(OnboardingStep.allCases.count)"]
        switch state.step {
        case .welcome:
            lines += ["title: \(welcomeTitle)", "text: \(welcomeLine)"]
            lines += points.map { "point: \($0.title) [\($0.fact)]: \($0.line)" }
        case .permissions:
            lines += ["title: \(permissionsTitle)", "text: \(permissionsLine)"]
            lines.append("permission: \(screenTitle) [\(screenTag)]: \(screenLine)")
            switch state.screen {
            case .notAsked: lines.append("  button: \(allowTitle)")
            case .waiting:
                lines.append("  text: \(waitingLine)")
                lines.append("  button: \(settingsTitle)\(state.canReopen ? "; button: \(reopenTitle)" : "")")
            case .reopen:
                lines.append("  text: \(reopenLine)")
                if state.canReopen { lines.append("  button: \(reopenTitle)") }
            case .granted: lines.append("  status: \(allowedTitle)")
            }
            lines.append("permission: \(notificationsTitle) [\(notificationsTag)]: \(notificationsLine)")
            switch state.notifications {
            case .notAsked: lines.append("  button: \(allowTitle)")
            case .allowed: lines.append("  status: \(allowedTitle)")
            case .denied: lines += ["  text: \(deniedLine)", "  button: \(settingsTitle)"]
            case .unavailable: lines.append("  text: \(unavailableLine)")
            }
            lines.append("text: \(nothingElse)")
            if state.screen != .granted { lines.append("text: \(later)") }
        case .setup:
            lines += ["title: \(setupTitle)", "text: \(setupLead)"]
            lines.append("\(MenuSettings.appearanceTitle): " + AppearanceChoice.allCases
                .map { $0 == settings.appearance ? "[\($0.title)]" : $0.title }.joined(separator: " "))
            lines.append("heading: \(whereTitle)")
            let presence = settings.presence
            lines.append("[\(presence.showsInMenuBar ? "x" : " ")] \(Presence.menuBarTitle)\(presence.menuBarIsLocked ? " (locked)" : ""): \(menuBarLine)")
            lines.append("[\(presence.showsInDock ? "x" : " ")] \(Presence.dockTitle)\(presence.dockIsLocked ? " (locked)" : ""): \(dockLine)")
            if presence.hasLockedOne { lines.append("text: \(Presence.lastOneNote)") }
            if settings.loginItem != .unavailable {
                lines.append("[\(settings.loginItem != .off ? "x" : " ")] \(MenuSettings.loginTitle)")
            }
            lines.append("text: \(setupLine)")
        }
        if state.step.previous != nil { lines.append("button: \(backTitle)") }
        lines.append("button: \(state.step.continueTitle) (Return)")
        return lines
    }
}
