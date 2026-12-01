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
    /// The same controls as the menu-bar item, in a window. A crowded menu bar (the notch,
    /// Bartender) can hide a new item, so opening the app always shows this window.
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
    /// waiting at most 30 seconds in case a stop hangs.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard RecorderModel.shared.hasWorkInFlight else { return .terminateNow }
        Task {
            let work = Task { await RecorderModel.shared.finishBeforeQuit() }
            let deadline = Task { try? await Task.sleep(for: .seconds(30)) }
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await work.value }
                group.addTask { await deadline.value }
                await group.next()
                group.cancelAll()
            }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func showWindow() {
        let window = self.window ?? {
            let window = NSWindow(contentViewController: NSHostingController(rootView: MenuView()))
            window.title = "OneHertz"
            window.styleMask = [.titled, .closable, .miniaturizable]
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
