import AppKit
import SwiftUI

/// How far in from the window's left edge the toolbar starts, so the window's own traffic
/// lights (drawn over a full-size content view) have room. The window sets it; a tool that
/// draws the panel alone leaves it at 0.
private struct TrafficLightInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var trafficLightInset: CGFloat {
        get { self[TrafficLightInsetKey.self] }
        set { self[TrafficLightInsetKey.self] = newValue }
    }
}

extension WorkspaceMetrics {
    /// The room the three traffic lights take at the toolbar's left, before the sidebar toggle.
    package static let trafficLightsWidth: CGFloat = 58
    static let toolbarButtonSize: CGFloat = 28
    static let searchFieldWidth: CGFloat = 192
    static let searchFieldMinimumWidth: CGFloat = 120
}

/// The 44 pt bar across the top, on the window's frame: the sidebar toggle, the title, the
/// capture controls when the window is wide enough for them, then "Finder" and the
/// inspector toggle. It is about the window and the capture. What acts on the clips (the
/// filter field, the sort, grid or list) is in `ClipsHeader`, directly over them; ⌘F is
/// still bound here, so it works whatever the centre column shows. It holds no state.
struct WorkspaceToolbar: View {
    /// Where ⌘B, ⇧⌘B and ⌘F go: the panel acts on them with its newest values.
    let keys: WorkspaceKeys
    let layout: WorkspaceLayout
    let summary: String?
    let actions: MenuActions
    /// The capture controls, when the window is wide enough to hold them in this row.
    var capture: WorkspaceStrip? = nil
    @Environment(\.trafficLightInset) private var inset

    /// What the bar shows at a width, widest first: "Finder" loses its word (help text
    /// stays), then the title goes. The toggles stay at every width.
    struct Arrangement: Equatable {
        var showsLabels = true
        var showsTitle = true

        static let ordered: [Arrangement] = [
            Arrangement(),
            Arrangement(showsLabels: false),
            Arrangement(showsLabels: false, showsTitle: false),
        ]
        static var narrowest: Arrangement { ordered[ordered.count - 1] }
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Arrangement.ordered.indices, id: \.self) { row(Arrangement.ordered[$0]) }
        }
        .padding(.horizontal, 12)
        .frame(height: WorkspaceMetrics.toolbarHeight)
        .background(WindowDragArea())
        .background(
            // ⌘F puts the cursor in the clips header's filter field.
            Button(Self.focusTitle) { keys.press(.filter) }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0).allowsHitTesting(false).accessibilityHidden(true))
    }

    func row(_ arrangement: Arrangement) -> some View {
        HStack(spacing: 8) {
            Color.clear.frame(width: inset, height: 1)
            toggle(
                "sidebar.left", on: layout.showsSidebar, help: Self.sidebarHelp, label: Self.sidebarTitle,
                key: "b", modifiers: .command, sends: .sidebar)
            if arrangement.showsTitle {
                Text(Self.title)
                    .font(.paneFont(13, .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .help(summary ?? "")
            }
            if let capture {
                Rectangle().fill(Palette.line).frame(width: 1, height: 16).padding(.horizontal, 2)
                capture
            }
            Spacer(minLength: 8)
            finderButton(labelled: arrangement.showsLabels)
            toggle(
                "sidebar.right", on: layout.showsInspector, help: Self.inspectorHelp, label: Self.inspectorTitle,
                key: "b", modifiers: [.command, .shift], sends: .inspector)
        }
    }

    private func toggle(
        _ symbol: String, on: Bool, help: String, label: String, key: KeyEquivalent, modifiers: EventModifiers,
        sends: WorkspaceKeys.Key
    ) -> some View {
        Button { keys.press(sends) } label: {
            Image(systemName: symbol).font(.paneFont(14))
        }
        .buttonStyle(.controlIcon(.bare, isOn: on))
        .keyboardShortcut(key, modifiers: modifiers)
        .help(help)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func finderButton(labelled: Bool) -> some View {
        Button { actions.openFolder() } label: {
            ControlLabel(labelled ? Self.finderTitle : nil, symbol: "folder")
        }
        // The text colour, not the accent colour: the header lies on the window's frame, which
        // takes colour from behind the window, and accent blue on it measured under 2:1 with
        // something light behind (2026-12-15).
        .buttonStyle(.control(
            .bare, width: labelled ? nil : WorkspaceMetrics.toolbarButtonSize, tint: .primary.opacity(0.85), padding: 6))
        .fixedSize()
        .help(Self.finderHelp)
        .accessibilityLabel(Self.finderTitle)
    }

    // MARK: Words

    static let title = "OneHertz"
    static let focusTitle = "Filter Clips"
    static let sidebarTitle = "Sidebar"
    static let inspectorTitle = "Inspector"
    static let sidebarHelp = "Show or hide the sidebar (⌘B)"
    static let inspectorHelp = "Show or hide the inspector (⇧⌘B)"
    static let finderTitle = "Finder"
    static let finderHelp = "Show the recordings folder in Finder"

    /// The words of the bar, in reading order.
    static func labels(layout: WorkspaceLayout, summary: String?) -> [String] {
        [
            "button: \(sidebarTitle) (⌘B; \(layout.showsSidebar ? "on" : "off"); help: \(sidebarHelp))",
            "title: \(title)\(summary.map { " (help: \($0))" } ?? "")",
            "button: \(finderTitle) (help: \(finderHelp))",
            "button: \(inspectorTitle) (⇧⌘B; \(layout.showsInspector ? "on" : "off"); help: \(inspectorHelp))",
        ]
    }
}

/// The toolbar's empty area: it moves the window, and a double click zooms it.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) {}

    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                window?.performZoom(nil)
            } else {
                window?.performDrag(with: event)
            }
        }
    }
}
