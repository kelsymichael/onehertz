import AppKit
import SwiftUI

/// The window a view sits in, for the one thing the workspace asks of it: to grow when the
/// person opens a panel it has no room for.
@MainActor
final class WindowReach {
    fileprivate weak var view: NSView?

    /// Whether the person is dragging the window's edge right now.
    var isResizing: Bool { view?.window?.inLiveResize ?? false }

    /// Makes the window's content at least this wide, as a Finder window does when its
    /// sidebar is opened: the left edge stays, unless the screen ends first; never past the
    /// screen's width. A window already that wide, or full screen, is left alone.
    func widen(to width: CGFloat) {
        guard let window = view?.window, !window.styleMask.contains(.fullScreen),
              let content = window.contentView?.frame.width,
              let frame = Self.frame(window.frame, contentWidth: content, widenedTo: width, on: window.screen?.visibleFrame)
        else { return }
        window.setFrame(frame, display: true, animate: true)
    }

    /// The window's new frame, or nil when it is wide enough already.
    nonisolated static func frame(_ frame: CGRect, contentWidth: CGFloat, widenedTo width: CGFloat, on screen: CGRect?) -> CGRect? {
        guard width > contentWidth else { return nil }
        var new = frame
        new.size.width += width - contentWidth
        if let screen {
            new.size.width = min(new.size.width, screen.width)
            new.origin.x = max(screen.minX, min(new.origin.x, screen.maxX - new.width))
        }
        return new == frame ? nil : new
    }
}

/// Puts a `WindowReach` in touch with the window of the view it is behind.
struct WindowAnchor: NSViewRepresentable {
    let reach: WindowReach

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        reach.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { reach.view = view }
}
