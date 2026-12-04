import AppKit
import OneHertzUI
import SwiftUI

@main
struct OneHertzApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let model = RecorderModel.shared

    var body: some Scene {
        MenuBarExtra {
            MenuView()
        } label: {
            MenuBarMark(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The same controls as the menu-bar item, in a window that can be moved, resized and
    /// kept open. It opens at launch, when the app is opened again (a crowded menu bar, the
    /// notch or Bartender can hide a new item), from the window button in the menu-bar
    /// panel, and when something needs a look. Its size and place are kept between launches.
    private var window: NSWindow?
    private var signals: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A menu-bar app: no Dock icon, even when run outside its bundle.
        NSApplication.shared.setActivationPolicy(.accessory)
        RecorderModel.shared.onAttention = { [weak self] in self?.showWindow() }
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
        showWindow()
    }

    /// Opening the app again (Finder, Spotlight, `open`) brings the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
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
            let controller = NSHostingController(rootView: MenuView(host: .window))
            // The panel's smallest size is the window's; nothing caps how large it grows.
            controller.sizingOptions = [.minSize]
            let window = NSWindow(contentViewController: controller)
            window.title = "OneHertz"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: MenuPanel.width, height: MenuPanel.height))
            window.isReleasedWhenClosed = false
            window.center()
            window.setFrameAutosaveName("OneHertzControls")
            self.window = window
            return window
        }()
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
    }
}
