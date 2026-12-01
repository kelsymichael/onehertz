import AppKit
import Observation
import Sparkle
import SwiftUI

/// Updates for public builds, through Sparkle.
///
/// script/release.sh writes the update feed's URL and the EdDSA public key into a public
/// build's Info.plist. Sparkle installs only an update signed with the matching private key,
/// which stays in the maintainer's keychain. A dev build has neither key, so this stays off
/// and AppUpdater rebuilds the checkout instead.
///
/// Nothing is fetched until the person agrees: Sparkle asks on the second launch whether to
/// check automatically, and "Check automatically" turns it off again at any time.
@MainActor
@Observable
final class ReleaseUpdater: NSObject {
    /// True in a public build that names its update feed and key.
    let isAvailable: Bool
    private(set) var canCheckForUpdates = false
    /// A newer version that a scheduled check found while OneHertz was in the background.
    /// The menu-bar mark and the window offer it instead of a window that takes focus.
    private(set) var availableVersion: String?
    /// The person chose to install while recording. The update installs once it stops.
    private(set) var isWaitingForRecording = false
    var checksAutomatically = false {
        didSet {
            guard let updater = controller?.updater, updater.automaticallyChecksForUpdates != checksAutomatically else { return }
            updater.automaticallyChecksForUpdates = checksAutomatically
        }
    }

    /// Whether the model that owns this updater is recording. Set by that model.
    @ObservationIgnored var isRecording: @MainActor () -> Bool = { false }
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var pendingInstall: (() -> Void)?

    override init() {
        let info = Bundle.main.infoDictionary ?? [:]
        let feed = info["SUFeedURL"] as? String ?? ""
        let key = info["SUPublicEDKey"] as? String ?? ""
        isAvailable = !feed.isEmpty && !key.isEmpty
        super.init()
    }

    /// Starts Sparkle once the app has finished launching. Does nothing in a dev build.
    func start() {
        guard isAvailable, controller == nil else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
        self.controller = controller
        let updater = controller.updater
        observations = [
            updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
                MainActor.assumeIsolated { self?.canCheckForUpdates = updater.canCheckForUpdates }
            },
            updater.observe(\.automaticallyChecksForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
                MainActor.assumeIsolated { self?.checksAutomatically = updater.automaticallyChecksForUpdates }
            },
        ]
    }

    /// Shows Sparkle's window: the update it already found, or a fresh check.
    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    /// Called once a recording has stopped and its movie is closed.
    func recordingDidStop() {
        guard let install = pendingInstall else { return }
        pendingInstall = nil
        isWaitingForRecording = false
        install()
    }
}

extension ReleaseUpdater: SPUUpdaterDelegate {
    /// "Install and Relaunch" quits OneHertz. A recording can run for hours, so it is not
    /// cut short: the update waits until the person stops it. Quitting installs it too.
    func updater(
        _ updater: SPUUpdater,
        shouldPostponeRelaunchForUpdate item: SUAppcastItem,
        untilInvokingBlock installHandler: @escaping () -> Void
    ) -> Bool {
        guard isRecording() else { return false }
        pendingInstall = installHandler
        isWaitingForRecording = true
        return true
    }
}

/// Gentle reminders: OneHertz has no Dock icon, so a scheduled check that finds an update
/// while the person is busy elsewhere marks the menu-bar item instead of opening a window.
extension ReleaseUpdater: @preconcurrency SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem,
        andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        immediateFocus
    }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        if !handleShowingUpdate {
            availableVersion = update.displayVersionString
        }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        availableVersion = nil
    }

    func standardUserDriverWillFinishUpdateSession() {
        availableVersion = nil
    }
}

struct ReleaseUpdateView: View {
    let updater: ReleaseUpdater

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let version = updater.availableVersion {
                    Button("Update to \(version)…") { updater.checkForUpdates() }
                } else {
                    Button("Check for Updates…") { updater.checkForUpdates() }
                        .disabled(!updater.canCheckForUpdates)
                }
                Spacer()
                Toggle("Check automatically", isOn: Binding(
                    get: { updater.checksAutomatically },
                    set: { updater.checksAutomatically = $0 }))
                    .toggleStyle(.checkbox)
                    .help("Once a day, ask GitHub whether a newer OneHertz is out.")
            }
            if updater.isWaitingForRecording {
                Text("The update installs when you stop recording.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
    }
}
