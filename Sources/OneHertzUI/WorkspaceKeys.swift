import AppKit
import SwiftUI

/// Where the workspace window's keys go: one object for the life of the window.
///
/// A button's `keyboardShortcut` does not always run the action of the newest pass. Seen
/// 2026-12-09 in the running window: after text was typed in the filter field, ⌘B ran an
/// action from an earlier pass, with that pass's `layout`, so it hid the sidebar but never
/// showed it, and ⌘, opened nothing with the sidebar hidden. So no shortcut's action
/// reads anything itself. Each one names its key here, and `handle` is set again by every
/// pass of `WorkspacePanel.body` to act on the values of that pass.
@MainActor
package final class WorkspaceKeys {
    package enum Key: Hashable, Sendable {
        case sidebar, inspector, filter, record, preferences, escape, quit
        /// ⌘1 to ⌘9: a place in the library panel, counted from 1 (`LibraryScope.places`).
        case place(Int)
    }

    /// What a key does now. Set by the newest pass of the panel's body.
    var handle: (Key) -> Void = { _ in }

    package init() {}

    package func press(_ key: Key) { handle(key) }
}

/// Escape for the window it is in, taken before the view that has the keyboard sees it.
///
/// Escape is read where key presses enter the app, so it does not depend on which view
/// has the keyboard (the filter field has it from launch on). It is left alone for any
/// other window (a popover, an update window, the menu-bar panel), with a modifier held,
/// and while text is being composed in the field. This is the version the maintainer
/// pressed Escape in on 2026-12-09; the hidden button with `keyboardShortcut(.escape)`
/// it replaced was not seen to fail (research/2026-12-09/stale-shortcuts).
struct EscapeKey: NSViewRepresentable {
    let pressed: @MainActor () -> Void

    func makeNSView(context: Context) -> Reader { Reader(pressed: pressed) }

    func updateNSView(_ view: Reader, context: Context) { view.pressed = pressed }

    /// Whether a key press is this window's Escape.
    static func takes(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, inThisWindow: Bool, composing: Bool) -> Bool {
        keyCode == escapeKeyCode && inThisWindow && !composing
            && modifiers.intersection([.command, .option, .control, .shift]).isEmpty
    }

    static let escapeKeyCode: UInt16 = 53

    final class Reader: NSView {
        var pressed: @MainActor () -> Void
        private var monitor: Any?

        init(pressed: @escaping @MainActor () -> Void) {
            self.pressed = pressed
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let taken = MainActor.assumeIsolated { self?.take(event) ?? false }
                return taken ? nil : event
            }
        }

        private func take(_ event: NSEvent) -> Bool {
            guard let window else { return false }
            let composing = (window.firstResponder as? NSTextView)?.hasMarkedText() ?? false
            guard EscapeKey.takes(
                keyCode: event.keyCode, modifiers: event.modifierFlags, inThisWindow: event.window === window, composing: composing)
            else { return false }
            pressed()
            return true
        }

        private func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        isolated deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}
