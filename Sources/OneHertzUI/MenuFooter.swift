import AppKit
import OneHertzCore
import SwiftUI

/// Where updates stand, as the footer shows it. A dev build's `AppUpdater` and a public
/// build's `ReleaseUpdater` both map to it, so the footer draws either the same way.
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

    /// The footer's update status as a person reads it.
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

/// The settings behind the footer's gear, as plain values.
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

    package init(playSpeed: ShareExporter.Speed = .x60, loginItem: LoginItem = .off, checksAutomatically: Bool? = nil) {
        self.playSpeed = playSpeed
        self.loginItem = loginItem
        self.checksAutomatically = checksAutomatically
    }

    package static let playSpeedTitle = "Play Button Speed"
    package static let loginTitle = "Open at Login"
    package static let loginApprovalTitle = "Open at Login (allow in System Settings)"
    package static let automaticTitle = "Check for Updates Automatically"

    /// "60×, an hour plays in 1 min".
    package static func title(for speed: ShareExporter.Speed) -> String {
        let hour = RecordingLibrary.Copy.Kind.share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight).seconds(masterFrames: 3600)
        return "\(speed.rawValue)×, an hour plays in \(RecordingLibrary.lengthLabel(seconds: hour))"
    }

    /// The menu as a person reads it.
    package var labels: [String] {
        var lines = ["settings menu:", "  \(Self.playSpeedTitle)"]
        lines += ShareExporter.Speed.allCases.map { "    \($0 == playSpeed ? "✓" : " ") \(Self.title(for: $0))" }
        switch loginItem {
        case .unavailable: break
        case .off: lines.append("    \(Self.loginTitle)")
        case .on: lines.append("  ✓ \(Self.loginTitle)")
        case .needsApproval: lines.append("  ✓ \(Self.loginApprovalTitle)")
        }
        if let checksAutomatically {
            lines.append("  \(checksAutomatically ? "✓" : " ") \(Self.automaticTitle)")
        }
        return lines
    }
}

/// The bottom row: the recordings folder and the settings on the left, update status and
/// Quit on the right.
package struct MenuFooter: View {
    let update: UpdateState?
    let settings: MenuSettings
    let actions: MenuActions

    package init(update: UpdateState?, settings: MenuSettings, actions: MenuActions = MenuActions()) {
        self.update = update
        self.settings = settings
        self.actions = actions
    }

    static let folderTitle = "Recordings"
    static let folderHelp = "Open the recordings folder in Finder"
    static let settingsTitle = "Settings"

    package var body: some View {
        HStack(spacing: 12) {
            Button {
                actions.openFolder()
            } label: {
                Label(Self.folderTitle, systemImage: "folder")
            }
            .help(Self.folderHelp)
            .fixedSize()
            settingsMenu
            Spacer(minLength: 4)
            if let update {
                UpdateStatusView(update: update, actions: actions.update)
                    .fixedSize()
                Text("·").foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            Button("Quit") { actions.quit() }
                .keyboardShortcut("q")
                .fixedSize()
        }
        .buttonStyle(.plain)
        .font(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private var settingsMenu: some View {
        Menu {
            Section(MenuSettings.playSpeedTitle) {
                Picker(MenuSettings.playSpeedTitle, selection: Binding(
                    get: { settings.playSpeed }, set: { actions.setPlaySpeed($0) })
                ) {
                    ForEach(ShareExporter.Speed.allCases, id: \.self) { speed in
                        Text(MenuSettings.title(for: speed)).tag(speed)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            if settings.loginItem != .unavailable || settings.checksAutomatically != nil {
                Divider()
            }
            if settings.loginItem != .unavailable {
                Toggle(
                    settings.loginItem == .needsApproval ? MenuSettings.loginApprovalTitle : MenuSettings.loginTitle,
                    isOn: Binding(get: { settings.loginItem != .off }, set: { actions.setOpensAtLogin($0) }))
            }
            if let checksAutomatically = settings.checksAutomatically {
                Toggle(MenuSettings.automaticTitle, isOn: Binding(
                    get: { checksAutomatically }, set: { actions.setChecksAutomatically($0) }))
                    .help("Once a day, ask GitHub whether a newer OneHertz is out.")
            }
        } label: {
            Image(systemName: "gearshape")
                .accessibilityLabel(Self.settingsTitle)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Play button speed, opening at login and updates")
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
