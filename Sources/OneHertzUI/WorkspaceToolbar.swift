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

/// The 44 pt bar across the top: the sidebar toggle, the title, then the filter field, the
/// grid/list switch, the sort menu, "Finder" and the inspector toggle. It holds no state of
/// its own: the query and its focus belong to the panel.
struct WorkspaceToolbar: View {
    @Binding var query: String
    var searchFocus: FocusState<Bool>.Binding
    /// Where ⌘B, ⇧⌘B and ⌘F go: the panel acts on them with its newest values.
    let keys: WorkspaceKeys
    let layout: WorkspaceLayout
    let settings: MenuSettings
    let summary: String?
    let actions: MenuActions
    /// The capture controls, when the window is wide enough to hold them in this row.
    var capture: WorkspaceStrip? = nil
    @Environment(\.trafficLightInset) private var inset

    /// What the bar shows at a width, widest first. The filter field shrinks first (192 to
    /// 120 pt, inside every arrangement); then "Finder" and the sort menu lose their words
    /// (help text stays); then the title goes. The toggles, the filter and the layout
    /// switch stay at every width.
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
            // ⌘F puts the cursor in the filter field.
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
            filterField
            LayoutSwitch(layout: settings.layout, choose: actions.setLayout)
                .fixedSize()
            sortMenu(labelled: arrangement.showsLabels)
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

    private var filterField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.paneFont(12))
                .foregroundStyle(.secondary)
            TextField(Self.searchPrompt, text: $query)
                .textFieldStyle(.plain)
                .font(.paneFont(12))
                .focused(searchFocus)
                .help(Self.searchHelp)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.paneFont(12)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(Self.clearHelp)
                .accessibilityLabel(Self.clearTitle)
            }
        }
        .padding(.horizontal, 8)
        .frame(minWidth: WorkspaceMetrics.searchFieldMinimumWidth, idealWidth: WorkspaceMetrics.searchFieldMinimumWidth, maxWidth: WorkspaceMetrics.searchFieldWidth)
        .frame(height: ControlHeight.regular.points)
        .background(ControlMetrics.shape.fill(Palette.well))
    }

    private func sortMenu(labelled: Bool) -> some View {
        Menu {
            Picker(Self.sortHelp, selection: Binding(get: { settings.sort }, set: { actions.setSort($0) })) {
                ForEach(ClipSort.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            MenuFace(
                kind: .bare, width: labelled ? nil : WorkspaceMetrics.toolbarButtonSize,
                tint: settings.sort == .newest ? nil : Palette.length, padding: 6, showsChevron: labelled
            ) {
                // The words say it is the sort; the arrows stand for them where they do not fit.
                if labelled { Text(settings.sort.shortTitle) } else { Image(systemName: "arrow.up.arrow.down") }
            }
        }
        .controlMenu()
        .fixedSize()
        .help(labelled ? Self.sortHelp : "\(Self.sortHelp): \(settings.sort.title)")
        .accessibilityLabel(Self.sortHelp)
    }

    private func finderButton(labelled: Bool) -> some View {
        Button { actions.openFolder() } label: {
            ControlLabel(labelled ? Self.finderTitle : nil, symbol: "folder")
        }
        .buttonStyle(.control(.bare, width: labelled ? nil : WorkspaceMetrics.toolbarButtonSize, tint: .accentColor, padding: 6))
        .fixedSize()
        .help(Self.finderHelp)
        .accessibilityLabel(Self.finderTitle)
    }

    // MARK: Words

    static let title = "OneHertz"
    static let searchPrompt = "Filter clips…"
    static let searchHelp = "Filter the clips by app, window or time (⌘F)"
    static let focusTitle = "Filter Clips"
    static let clearTitle = "Clear Filter"
    static let clearHelp = "Clear the filter (Escape)"
    static let sidebarTitle = "Sidebar"
    static let inspectorTitle = "Inspector"
    static let sidebarHelp = "Show or hide the sidebar (⌘B)"
    static let inspectorHelp = "Show or hide the inspector (⇧⌘B)"
    static let sortHelp = "Sort the clips"
    static let finderTitle = "Finder"
    static let finderHelp = "Show the recordings folder in Finder"

    /// The words of the bar, in reading order.
    static func labels(query: String, layout: WorkspaceLayout, settings: MenuSettings, summary: String?) -> [String] {
        let sorts = ClipSort.allCases.map { $0 == settings.sort ? "[\($0.title)]" : $0.title }.joined(separator: ", ")
        return [
            "button: \(sidebarTitle) (⌘B; \(layout.showsSidebar ? "on" : "off"); help: \(sidebarHelp))",
            "title: \(title)\(summary.map { " (help: \($0))" } ?? "")",
            "filter field (⌘F; help: \(searchHelp)): \(query.isEmpty ? searchPrompt : query)"
                + (query.isEmpty ? "" : "; button: \(clearTitle) (help: \(clearHelp))"),
            "switch: [\(settings.layout == .grid ? "grid" : "list")] grid, list",
            "sort menu: \(sorts) (shows: \(settings.sort.shortTitle); help: \(sortHelp))",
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
