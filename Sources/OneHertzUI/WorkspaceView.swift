import AppKit
import OneHertzCore
import SwiftUI

/// The workspace window: a sidebar, the clips by day, and an inspector for the selected
/// clip. Like `MenuView`, it reads `RecorderModel` and hands plain values to
/// `WorkspacePanel`, which a tool can also draw with made-up values.
package struct WorkspaceView: View {
    private let model: RecorderModel
    /// One for the life of the window, whichever pass a shortcut's action comes from.
    private let keys = WorkspaceKeys()

    package init(model: RecorderModel = .shared) {
        self.model = model
    }

    package var body: some View {
        panel
            // The window's content runs under its transparent title bar: the toolbar is the
            // title bar, with room at its left for the traffic lights.
            .environment(\.trafficLightInset, WorkspaceMetrics.trafficLightsWidth)
            .ignoresSafeArea(.container, edges: .top)
            // The app totals are read when the overview first comes into view (the sidebar, or
            // the strip's popover), not at every launch.
            .onAppear { model.refresh() }
            .background(WindowVisibility { shown in model.setShown(.window, shown) })
    }

    /// Nothing here reads the values that change every second of a recording: `live` and
    /// `livePicture` read them inside the views that show them (see `MenuView.panel`).
    package var panel: WorkspacePanel {
        // Drawn again when the day turns, for "Today" and the overview.
        _ = model.listedDay
        var settings = model.settings
        settings.showsOverview = true
        return WorkspacePanel(
            capture: model.captureState,
            live: { model.liveCapture },
            livePicture: { model.livePicture(for: $0) },
            notice: model.notice,
            recordings: model.recordings,
            details: { model.details(for: $0) },
            playback: { model.playback(for: $0) },
            primary: model.primaryCopy,
            exporting: { model.exporting($0) },
            update: model.updateState,
            settings: settings,
            layout: WorkspaceLayout(showsSidebar: model.workspaceShowsSidebar, showsInspector: model.workspaceShowsInspector),
            actions: .wired(to: model, host: .window),
            keys: keys,
            notesFailure: model.notesFailure,
            projects: model.projects.projects,
            apps: model.appTotals, session: model.sessionExport, sessions: model.sessions)
    }
}
