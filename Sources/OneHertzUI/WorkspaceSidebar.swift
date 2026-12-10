import AppKit
import CoreGraphics
import OneHertzCore
import SwiftUI

/// The sidebar, reading the live values itself when it is given them: this view, not the
/// panel around it, is what the model's once-a-second writes redraw. The overview's charts
/// are an `Equatable` view of plain values, so SwiftUI skips them on every such redraw.
struct LiveWorkspaceSidebar: View {
    let state: CaptureState
    let preview: CGImage?
    let live: (@MainActor () -> LiveCapture)?
    let update: UpdateState?
    let settings: MenuSettings
    let stats: UsageStats
    let apps: [SessionContext.App]?
    let calendar: Calendar
    /// The masters' total size, for the footer.
    let totalBytes: Int
    let showsPreferences: Bool
    let actions: MenuActions
    let setShowsPreferences: (Bool) -> Void
    /// The app the clips are filtered by, and how an app's row sets the filter.
    var filteredApp: String? = nil
    var setFilter: ((String) -> Void)? = nil

    /// Whether this window is on screen (shown, not fully covered, not closed). While it is
    /// not, the live values are not read, so the once-a-second writes redraw nothing here.
    @State private var windowShown = true

    var body: some View {
        let now = windowShown ? live?() : nil
        let shown = now.map { state.with($0) } ?? state
        SidebarFrame(
            state: state, update: update, settings: settings, stats: stats, apps: apps, calendar: calendar,
            totalBytes: totalBytes, showsPreferences: showsPreferences, actions: actions,
            setShowsPreferences: setShowsPreferences, filteredApp: filteredApp, setFilter: setFilter
        ) {
            PreviewCard(state: shown, image: now.map(\.preview) ?? preview, speed: settings.playSpeed)
        }
        .background(WindowVisibility { windowShown = $0 })
    }
}

/// State, preview card, Record, display picker, the always-open overview and the footer
/// ("120× · 3.04 GB", Quit). The gear swaps it for `PreferencesPane`.
struct WorkspaceSidebar: View {
    let state: CaptureState
    let preview: CGImage?
    let update: UpdateState?
    let settings: MenuSettings
    let stats: UsageStats
    let apps: [SessionContext.App]?
    let calendar: Calendar
    let totalBytes: Int
    let showsPreferences: Bool
    let actions: MenuActions
    let setShowsPreferences: (Bool) -> Void
    /// The app the clips are filtered by, and how an app's row sets the filter.
    var filteredApp: String? = nil
    var setFilter: ((String) -> Void)? = nil

    var body: some View {
        SidebarFrame(
            state: state, update: update, settings: settings, stats: stats, apps: apps, calendar: calendar,
            totalBytes: totalBytes, showsPreferences: showsPreferences, actions: actions,
            setShowsPreferences: setShowsPreferences, filteredApp: filteredApp, setFilter: setFilter
        ) {
            PreviewCard(state: state, image: preview, speed: settings.playSpeed)
        }
    }

    static let preferencesHelp = "Preferences (⌘,)"
    static let quitHelp = "Quit OneHertz (⌘Q)"

    /// What a person reads in the sidebar, in order.
    static func labels(
        state: CaptureState, update: UpdateState?, settings: MenuSettings, stats: UsageStats, apps: [SessionContext.App]?,
        calendar: Calendar, totalBytes: Int, preview: Bool, showsPreferences: Bool, filteredApp: String? = nil
    ) -> [String] {
        if showsPreferences { return PreferencesPane.labels(update: update, settings: settings, bindsShortcuts: false) }
        var lines = ["header: OneHertz \(state.status); button: Preferences (help: \(preferencesHelp))"]
        lines += PreviewCard.labels(state: state, speed: settings.playSpeed, hasImage: preview)
        lines.append("button: \(state.recordTitle) (⌘R)\(state.canToggle ? "" : " (dimmed)"); help: \(state.recordHelp)")
        lines += PauseButton.labels(state: state)
        if state.choosesDisplay {
            lines.append("display picker (help: \(CaptureState.displayHelp)):")
            lines += state.displays.map { "  \($0.id == state.display?.id ? "✓" : " ") \($0.name)" }
        } else if let display = state.display {
            lines.append("display: \(display.name)")
        }
        lines += OverviewDetails.sidebarLabels(stats: stats, apps: apps, calendar: calendar, filters: true, filteredApp: filteredApp)
        if let update, update.status.isWorthShowing { lines += update.labels }
        lines.append("footer: \(WorkspaceText.footer(speed: settings.playSpeed, bytes: totalBytes)); button: Quit (help: \(quitHelp))")
        return lines
    }
}

/// The sidebar's drawing, with the preview card handed in: plain for `WorkspaceSidebar`, a
/// live leaf for `LiveWorkspaceSidebar`.
private struct SidebarFrame<Preview: View>: View {
    let state: CaptureState
    let update: UpdateState?
    let settings: MenuSettings
    let stats: UsageStats
    let apps: [SessionContext.App]?
    let calendar: Calendar
    let totalBytes: Int
    let showsPreferences: Bool
    let actions: MenuActions
    let setShowsPreferences: (Bool) -> Void
    /// The app the clips are filtered by, and how an app's row sets the filter.
    var filteredApp: String? = nil
    var setFilter: ((String) -> Void)? = nil
    @ViewBuilder let preview: Preview

    var body: some View {
        Group {
            if showsPreferences {
                PreferencesPane(update: update, settings: settings, actions: actions, bindsShortcuts: false) { setShowsPreferences(false) }
                    .padding(14)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 12) {
                        header
                        preview
                        HStack(spacing: 8) {
                            Button(state.recordTitle) { actions.toggleRecording() }
                                .buttonStyle(RecordButtonStyle(isRecording: state.isRecording))
                                .disabled(!state.canToggle)
                                .help(state.recordHelp)
                            if state.offersPause { PauseButton(state: state, height: 36, action: actions.togglePause) }
                        }
                        DisplayButton(state: state, choose: actions.chooseDisplay)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    ScrollView {
                        OverviewDetails(
                            stats: stats, apps: apps, calendar: calendar, style: .sidebar, filteredApp: filteredApp,
                            setFilter: setFilter
                        )
                        .equatable()
                            .padding(.horizontal, 14)
                            .padding(.vertical, 14)
                            .onAppear { actions.wantOverview() }
                    }
                    .scrollIndicators(.automatic)
                    VStack(alignment: .leading, spacing: 8) {
                        if let update, update.status.isWorthShowing {
                            UpdateStatusView(update: update, actions: actions.update)
                                .font(.callout)
                                .buttonStyle(.borderless)
                                .lineLimit(1)
                        }
                        footer
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
                    .padding(.top, 10)
                    .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.sidebar)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(dotColor)
                .frame(width: 10, height: 10)
                .overlay(Circle().stroke(dotColor.opacity(0.18), lineWidth: 2).padding(-2))
                .accessibilityHidden(true)
            Text("OneHertz")
                .font(.paneFont(13, .semibold))
                .lineLimit(1)
                .fixedSize()
            Text(state.status)
                .font(.paneFont(12.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Button { setShowsPreferences(true) } label: {
                Image(systemName: "gearshape")
                    .font(.paneFont(14))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help(WorkspaceSidebar.preferencesHelp)
            .accessibilityLabel("Preferences")
        }
        .frame(height: 24)
    }

    private var footer: some View {
        HStack {
            Text(WorkspaceText.footer(speed: settings.playSpeed, bytes: totalBytes))
                .font(.paneFont(11).monospaced())
                .foregroundStyle(.secondary)
                .help("An hour plays in \(MenuSettings.hourPlays(at: settings.playSpeed))")
            Spacer()
            Button("Quit") { actions.quit() }
                .buttonStyle(.plain)
                .font(.paneFont(11.5, .medium))
                .foregroundStyle(.secondary)
                .help(WorkspaceSidebar.quitHelp)
        }
    }

    private var dotColor: Color {
        switch state.phase {
        case .ready: .green
        case .starting, .saving, .paused: .orange
        case .recording: .red
        }
    }
}

