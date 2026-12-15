import AppKit
import OneHertzCore
import SwiftUI

/// Where updates stand, as the window shows it. A dev build's `AppUpdater` and a public
/// build's `ReleaseUpdater` both map to it, so the window draws either the same way.
package enum UpdateStatus: Equatable, Sendable {
    /// Nothing known yet: a button to check.
    case check(enabled: Bool)
    case upToDate
    case available(version: String)
    /// The person chose to install while recording; it installs once they stop.
    case waitingForRecording
    /// Dev builds: building the local checkout.
    case building
    /// Dev builds: a new build is ready.
    case readyToRestart
    case restarting
    /// Dev builds: the build failed.
    case failed(message: String)

    package var title: String {
        switch self {
        case .check: "Check for Updates"
        case .upToDate: "Up to date"
        case .available(let version): "Update to \(version)"
        case .waitingForRecording: "Updates after recording"
        case .building: "Building update…"
        case .readyToRestart: "Restart to Update"
        case .restarting: "Restarting…"
        case .failed: "Update failed"
        }
    }

    /// True when the person has something to do or watch: the capture pane shows it then.
    /// "Up to date" and "Check for Updates" live in Preferences.
    package var isWorthShowing: Bool {
        switch self {
        case .check, .upToDate: false
        default: true
        }
    }
}

/// The update status and the text its tooltip adds.
package struct UpdateState: Equatable, Sendable {
    package var status: UpdateStatus
    package var help: String?
    /// Dev builds that have a build log to show.
    package var hasLog: Bool

    package init(status: UpdateStatus, help: String? = nil, hasLog: Bool = false) {
        self.status = status
        self.help = help
        self.hasLog = hasLog
    }

    /// The update status as a person reads it.
    package var labels: [String] {
        var line = "update status: \(status.title)"
        if let help, !help.isEmpty { line += "; help: \(help)" }
        var lines = [line]
        if case .failed(let message) = status {
            lines.append("  menu: \(message) / \(hasLog ? "Show Build Log / " : "")Try Again")
        }
        return lines
    }
}

/// Light, dark, or whatever macOS uses. Only this app's windows follow it.
package enum AppearanceChoice: String, CaseIterable, Sendable {
    case system, light, dark

    package var title: String {
        switch self {
        case .system: "Auto"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// What `NSApp.appearance` is set to: nil follows the system.
    package var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// Clips as cards with pictures, or as a compact list.
/// The order of the clip list. A recording in progress always comes first.
package enum ClipSort: String, CaseIterable, Sendable {
    case newest, oldest, longest, largest, shortest, smallest

    package var title: String {
        switch self {
        case .newest: "Newest First"
        case .oldest: "Oldest First"
        case .longest: "Longest First"
        case .largest: "Largest First"
        case .shortest: "Shortest First"
        case .smallest: "Smallest First"
        }
    }

    /// The word on a toolbar menu: "Newest".
    package var shortTitle: String {
        switch self {
        case .newest: "Newest"
        case .oldest: "Oldest"
        case .longest: "Longest"
        case .largest: "Largest"
        case .shortest: "Shortest"
        case .smallest: "Smallest"
        }
    }

    /// `recordings` in this order. A recording with no length (not closed, unreadable)
    /// sorts as the shortest; ties keep newest first.
    package func sorted(_ recordings: [Recording]) -> [Recording] {
        func newer(_ a: Recording, _ b: Recording) -> Bool {
            (a.created ?? .distantPast, a.name) > (b.created ?? .distantPast, b.name)
        }
        return recordings.sorted { a, b in
            if a.isInProgress != b.isInProgress { return a.isInProgress }
            switch self {
            case .newest: return newer(a, b)
            case .oldest: return newer(b, a)
            case .longest:
                let (x, y) = (a.summary?.seconds ?? -1, b.summary?.seconds ?? -1)
                return x == y ? newer(a, b) : x > y
            case .largest:
                return a.bytes == b.bytes ? newer(a, b) : a.bytes > b.bytes
            case .shortest:
                let (x, y) = (a.summary?.seconds ?? -1, b.summary?.seconds ?? -1)
                return x == y ? newer(a, b) : x < y
            case .smallest:
                return a.bytes == b.bytes ? newer(a, b) : a.bytes < b.bytes
            }
        }
    }
}

package enum ClipLayout: String, CaseIterable, Sendable {
    case grid, list
}

/// The settings the window shows, as plain values.
package struct MenuSettings: Equatable, Sendable {
    package enum LoginItem: Equatable, Sendable {
        /// Not running from an app bundle (`swift run`, the snapshot tool): no such setting.
        case unavailable
        case off, on
        /// Registered, but macOS waits for the person to allow it in System Settings.
        case needsApproval
    }

    /// The speed of the share copy the play button makes.
    package var playSpeed: ShareExporter.Speed
    package var loginItem: LoginItem
    /// Nil in a build without public updates (dev builds rebuild their checkout instead).
    package var checksAutomatically: Bool?
    package var appearance: AppearanceChoice
    /// Whether new recordings log the front window's title with each frame.
    package var logsWindowTitles: Bool
    package var layout: ClipLayout
    package var sort: ClipSort
    /// Whether the overview above the clips shows its details. The menu-bar panel and the
    /// window each keep their own.
    package var showsOverview: Bool
    /// Where the app shows: the Dock, the menu bar, or both.
    package var presence: Presence
    /// The window's View menu: a day's brief clips fold into one line, every day but the
    /// first folds into a row, and an open day shows its timeline. The menu-bar panel keeps
    /// its own ways.
    package var foldsShortClips: Bool
    package var collapsesEarlierDays: Bool
    package var showsDayTimeline: Bool
    /// The window's library panel: the rows under "Library" and under "Projects" are put
    /// away, only the heading left.
    package var collapsesLibrary: Bool
    package var collapsesProjects: Bool

    package init(
        playSpeed: ShareExporter.Speed = .x60, loginItem: LoginItem = .off, checksAutomatically: Bool? = nil,
        appearance: AppearanceChoice = .system, logsWindowTitles: Bool = true, layout: ClipLayout = .grid,
        sort: ClipSort = .newest, showsOverview: Bool = false, presence: Presence = Presence(),
        foldsShortClips: Bool = true, collapsesEarlierDays: Bool = false, showsDayTimeline: Bool = true,
        collapsesLibrary: Bool = false, collapsesProjects: Bool = false
    ) {
        self.collapsesLibrary = collapsesLibrary
        self.collapsesProjects = collapsesProjects
        self.foldsShortClips = foldsShortClips
        self.collapsesEarlierDays = collapsesEarlierDays
        self.showsDayTimeline = showsDayTimeline
        self.presence = presence
        self.sort = sort
        self.showsOverview = showsOverview
        self.playSpeed = playSpeed
        self.loginItem = loginItem
        self.checksAutomatically = checksAutomatically
        self.appearance = appearance
        self.logsWindowTitles = logsWindowTitles
        self.layout = layout
    }

    package static let speedTitle = "Speed"
    package static let appearanceTitle = "Appearance"
    package static let welcomeTitle = "Show Welcome…"
    package static let loginTitle = "Open at Login"
    package static let loginApprovalTitle = "Open at Login (allow in System Settings)"
    package static let automaticTitle = "Check for Updates Automatically"
    package static let titlesTitle = "Log window titles"
    package static let titlesNote = "Each clip shows the app and window you used most. Titles stay in the recording's folder on this Mac; shared copies never include them, and anything shown to others uses app names only."

    /// "60×, an hour plays in 1 min".
    package static func title(for speed: ShareExporter.Speed) -> String {
        "\(speed.rawValue)×, an hour plays in \(hourPlays(at: speed))"
    }

    /// How long an hour of recording plays at a speed: "1 min".
    package static func hourPlays(at speed: ShareExporter.Speed) -> String {
        let hour = RecordingLibrary.Copy.Kind.share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight).seconds(masterFrames: 3600)
        return RecordingLibrary.lengthLabel(seconds: hour)
    }

    /// The Preferences pane as a person reads it.
    package var labels: [String] {
        var lines = ["\(Self.appearanceTitle): " + AppearanceChoice.allCases.map { $0 == appearance ? "[\($0.title)]" : $0.title }.joined(separator: " ")]
        switch loginItem {
        case .unavailable: break
        case .off: lines.append("[ ] \(Self.loginTitle)")
        case .on: lines.append("[x] \(Self.loginTitle)")
        case .needsApproval: lines.append("[x] \(Self.loginApprovalTitle)")
        }
        lines.append("[\(presence.showsInDock ? "x" : " ")] \(Presence.dockTitle)\(presence.dockIsLocked ? " (locked)" : "")")
        lines.append("[\(presence.showsInMenuBar ? "x" : " ")] \(Presence.menuBarTitle)\(presence.menuBarIsLocked ? " (locked)" : "")")
        if presence.hasLockedOne { lines.append("  note: \(Presence.lastOneNote)") }
        lines.append("[\(logsWindowTitles ? "x" : " ")] \(Self.titlesTitle)")
        lines.append("  note: \(Self.titlesNote)")
        if let checksAutomatically {
            lines.append("[\(checksAutomatically ? "x" : " ")] \(Self.automaticTitle)")
        }
        return lines
    }
}

/// The left pane's other face, behind the gear: appearance, login, window titles, updates.
struct PreferencesPane: View {
    let update: UpdateState?
    let settings: MenuSettings
    let actions: MenuActions
    /// Whether Done answers Escape and Quit answers ⌘Q. The workspace window binds both once,
    /// at panel level, so it passes false; the menu-bar panel keeps them here.
    let bindsShortcuts: Bool
    let done: () -> Void

    init(
        update: UpdateState?, settings: MenuSettings, actions: MenuActions, bindsShortcuts: Bool = true,
        done: @escaping () -> Void
    ) {
        self.update = update
        self.settings = settings
        self.actions = actions
        self.bindsShortcuts = bindsShortcuts
        self.done = done
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Preferences").font(.headline)
                Spacer()
                Button("Done") { done() }
                    .buttonStyle(.borderless)
                    .keyboardShortcut(bindsShortcuts ? KeyboardShortcut.cancelAction : nil)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(MenuSettings.appearanceTitle).font(.subheadline).foregroundStyle(.secondary)
                SegmentedControl(
                    title: MenuSettings.appearanceTitle,
                    items: AppearanceChoice.allCases.map { .init(value: $0, title: $0.title) },
                    selection: settings.appearance, fills: true
                ) { actions.setAppearance($0) }
            }
            VStack(alignment: .leading, spacing: 8) {
                if settings.loginItem != .unavailable {
                    Toggle(
                        settings.loginItem == .needsApproval ? MenuSettings.loginApprovalTitle : MenuSettings.loginTitle,
                        isOn: Binding(get: { settings.loginItem != .off }, set: { actions.setOpensAtLogin($0) }))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Toggle(Presence.dockTitle, isOn: Binding(
                        get: { settings.presence.showsInDock }, set: { actions.setShowsInDock($0) }))
                        .disabled(settings.presence.dockIsLocked)
                    Toggle(Presence.menuBarTitle, isOn: Binding(
                        get: { settings.presence.showsInMenuBar }, set: { actions.setShowsInMenuBar($0) }))
                        .disabled(settings.presence.menuBarIsLocked)
                    if settings.presence.hasLockedOne {
                        Text(Presence.lastOneNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 20)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Toggle(MenuSettings.titlesTitle, isOn: Binding(
                        get: { settings.logsWindowTitles }, set: { actions.setLogsWindowTitles($0) }))
                    Text(MenuSettings.titlesNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 20)
                }
                if let checksAutomatically = settings.checksAutomatically {
                    Toggle(MenuSettings.automaticTitle, isOn: Binding(
                        get: { checksAutomatically }, set: { actions.setChecksAutomatically($0) }))
                        .help("Once a day, ask GitHub whether a newer OneHertz is out.")
                }
            }
            .toggleStyle(.checkbox)
            .font(.callout)
            Button(MenuSettings.welcomeTitle) { actions.showWelcome() }
                .buttonStyle(.borderless)
                .font(.callout)
                .help("What OneHertz does, its permissions, appearance and where it shows")
            Spacer(minLength: 0)
            if let update {
                UpdateStatusView(update: update, actions: actions.update)
                    .font(.callout)
                    .buttonStyle(.borderless)
            }
            Divider()
            HStack {
                Text("OneHertz \(OneHertz.version)")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Quit OneHertz") { actions.quit() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red)
                    .keyboardShortcut(bindsShortcuts ? KeyboardShortcut("q") : nil)
            }
            .font(.callout)
        }
    }

    static func labels(update: UpdateState?, settings: MenuSettings, bindsShortcuts: Bool = true) -> [String] {
        var lines = ["title: Preferences; button: Done"] + settings.labels + ["button: \(MenuSettings.welcomeTitle)"]
        if let update { lines += update.labels }
        lines += ["text: OneHertz \(OneHertz.version)", "button: Quit OneHertz\(bindsShortcuts ? " (⌘Q)" : "")"]
        return lines
    }
}

struct UpdateStatusView: View {
    let update: UpdateState
    let actions: UpdateActions

    var body: some View {
        switch update.status {
        case .check(let enabled):
            Button(update.status.title) { actions.check() }
                .disabled(!enabled)
                .help(update.help ?? "Look for a newer OneHertz")
        case .upToDate:
            Button {
                actions.check()
            } label: {
                Label {
                    Text(update.status.title)
                } icon: {
                    Image(systemName: "checkmark").foregroundStyle(.green)
                }
            }
            .help(update.help ?? "Check again")
        case .available:
            Button {
                actions.check()
            } label: {
                Label(update.status.title, systemImage: "arrow.up.circle.fill")
            }
            .foregroundStyle(.tint)
        case .readyToRestart:
            Button(update.status.title) { actions.restart() }
                .foregroundStyle(.tint)
                .help(update.help ?? "")
        case .waitingForRecording:
            Label(update.status.title, systemImage: "clock")
                .help("The update installs when you stop recording.")
        case .building, .restarting:
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                Text(update.status.title)
            }
        case .failed(let message):
            Menu {
                Text(message)
                if update.hasLog, let showLog = actions.showLog {
                    Button("Show Build Log") { showLog() }
                }
                Button("Try Again") { actions.check() }
            } label: {
                Label(update.status.title, systemImage: "exclamationmark.triangle.fill")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .foregroundStyle(.orange)
        }
    }
}
