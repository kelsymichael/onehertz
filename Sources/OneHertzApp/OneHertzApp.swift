import AppKit
import OneHertzUI
import SwiftUI

@main
struct OneHertzApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let model = RecorderModel.shared

    var body: some Scene {
        MenuBarExtra(isInserted: Binding(
            get: { model.presence.showsInMenuBar }, set: { model.setShowsInMenuBar($0) })
        ) {
            MenuView()
        } label: {
            MenuBarMark(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The workspace (sidebar, clips by day, inspector), in a window that can be moved, resized and
    /// kept open. It opens at launch, when the app is opened again (a crowded menu bar, the
    /// notch or Bartender can hide a new item), from the window button in the menu-bar
    /// panel, and when something needs a look. Its size and place are kept between launches.
    private var window: NSWindow?
    /// The first-run window: what the app is, its permissions, appearance and where it
    /// shows. Finishing or closing it opens the workspace.
    private var welcome: NSWindow?
    private var welcomeObserver: NSObjectProtocol?
    private var signals: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The Dock icon follows Preferences (none unless chosen, even when run outside its
        // bundle); ONEHERTZ_SHOW_IN_DOCK=1 shows it for this launch without changing them.
        applyPresence()
        RecorderModel.shared.onPresenceChange = { [weak self] in self?.applyPresence() }
        RecorderModel.shared.onAttention = { [weak self] in
            // During the first run the notice waits in the workspace.
            if self?.welcome == nil { self?.showWindow() }
        }
        RecorderModel.shared.startReleaseUpdates()
        // Light or dark as chosen in Preferences, for the window and the menu-bar panel.
        RecorderModel.shared.applyAppearance()
        // `kill`, `killall` or a logout quit the app the normal way, so the movie is closed.
        signals = [SIGTERM, SIGINT, SIGHUP].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { NSApplication.shared.terminate(nil) }
            source.resume()
            return source
        }
        RecorderModel.shared.onOnboardingFinished = { [weak self] in self?.closeWelcome() }
        RecorderModel.shared.onShowWelcome = { [weak self] in self?.showWelcome() }
        if RecorderModel.shared.needsOnboarding() { showWelcome() } else { showWindow() }
    }

    /// A fixed-size window with only a close button. Closing it, by its button or by
    /// finishing, opens the workspace; only finishing marks the first run as done.
    private func showWelcome() {
        let welcome = self.welcome ?? {
            let controller = NSHostingController(rootView: OnboardingView())
            let window = NSWindow(contentViewController: controller)
            window.title = "Welcome to OneHertz"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.setContentSize(NSSize(width: OnboardingMetrics.width, height: OnboardingMetrics.height))
            window.isReleasedWhenClosed = false
            window.center()
            welcomeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.welcome = nil
                    self?.showWindow()
                }
            }
            self.welcome = window
            return window
        }()
        NSApplication.shared.activate()
        welcome.makeKeyAndOrderFront(nil)
    }

    private func closeWelcome() {
        // Its close opens the workspace; with no first-run window open, open it here.
        if let welcome { welcome.close() } else { showWindow() }
    }

    private func applyPresence() {
        let shown = RecorderModel.shared.presence.dockIsShown(environment: ProcessInfo.processInfo.environment)
        let app = NSApplication.shared
        let policy: NSApplication.ActivationPolicy = shown ? .regular : .accessory
        guard app.activationPolicy() != policy else { return }
        app.setActivationPolicy(policy)
        // Changing the policy deactivates the app; an open window stays and is brought back.
        if let front = [welcome, window].compactMap({ $0 }).first(where: \.isVisible) {
            app.activate()
            front.makeKeyAndOrderFront(nil)
        }
    }

    /// Opening the app again (Finder, Spotlight, `open`) brings the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let welcome { welcome.makeKeyAndOrderFront(nil) } else { showWindow() }
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Quitting while recording, starting, saving or making a copy finishes that first,
    /// waiting at most 30 seconds in case a stop hangs. Whichever comes first answers; a
    /// task group would wait for the hung work as well.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard RecorderModel.shared.hasWorkInFlight else { return .terminateNow }
        guard !isWaitingToQuit else { return .terminateLater }
        isWaitingToQuit = true
        Task {
            await RecorderModel.shared.finishBeforeQuit()
            self.replyToQuit(sender)
        }
        Task {
            try? await Task.sleep(for: Self.quitDeadline)
            self.replyToQuit(sender)
        }
        return .terminateLater
    }

    static let quitDeadline = Duration.seconds(30)
    private var isWaitingToQuit = false

    private func replyToQuit(_ sender: NSApplication) {
        guard isWaitingToQuit else { return }
        isWaitingToQuit = false
        sender.reply(toApplicationShouldTerminate: true)
    }

    private func showWindow() {
        let window = self.window ?? {
            let controller = NSHostingController(rootView: WorkspaceView())
            // The panel's smallest size, which follows the columns it shows, is the window's;
            // nothing caps how large it grows.
            controller.sizingOptions = [.minSize]
            let window = NSWindow(contentViewController: controller)
            window.title = "OneHertz"
            // The toolbar is the title bar: a transparent one over a full-size content view,
            // so the real traffic lights sit in it. The toolbar moves the window itself.
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = false
            window.setContentSize(NSSize(width: WorkspaceMetrics.defaultWidth, height: WorkspaceMetrics.defaultHeight))
            window.isReleasedWhenClosed = false
            window.center()
            // A new name: the old window's saved frame is the menu panel's small size.
            window.setFrameAutosaveName("OneHertzWorkspace")
            keepTrafficLightsInTheToolbar(of: window)
            self.window = window
            return window
        }()
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private var windowObservers: [NSObjectProtocol] = []

    /// The traffic lights are centred in a 44 pt toolbar instead of the standard title bar:
    /// the title bar's container is made as tall as the toolbar and each button is centred
    /// in it, now and after anything that lays them out again.
    private func keepTrafficLightsInTheToolbar(of window: NSWindow) {
        let place: @MainActor () -> Void = { [weak window] in
            guard let window, !window.styleMask.contains(.fullScreen),
                  let container = window.standardWindowButton(.closeButton)?.superview?.superview
            else { return }
            let height = WorkspaceMetrics.toolbarHeight
            let frame = NSRect(x: container.frame.minX, y: window.frame.height - height, width: container.frame.width, height: height)
            if container.frame != frame { container.frame = frame }
            // AppKit keeps each button's distance from the container's bottom edge, so a
            // taller container alone leaves them low (6 pt, seen 2026-12-09): centre each.
            for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                guard let button = window.standardWindowButton(kind) else { continue }
                let y = ((height - button.frame.height) / 2).rounded()
                if button.frame.origin.y != y { button.setFrameOrigin(NSPoint(x: button.frame.origin.x, y: y)) }
            }
        }
        windowObservers = [
            NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification, NSWindow.didBecomeKeyNotification,
            NSWindow.didExitFullScreenNotification, NSWindow.didDeminiaturizeNotification,
        ].map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { _ in
                MainActor.assumeIsolated { place() }
            }
        }
        place()
    }
}
