import AppKit
import OneHertzCore
import SwiftUI

/// The window and the menu-bar menu. It reads the model and hands plain values to
/// `MenuPanel`, which a tool can also draw with made-up values.
package struct MenuView: View {
    private let model: RecorderModel

    package init(model: RecorderModel = .shared) {
        self.model = model
    }

    package var body: some View {
        panel.onAppear { model.refresh() }
    }

    package var panel: MenuPanel {
        MenuPanel(
            capture: capture,
            preview: model.livePreview,
            notice: model.notice,
            recordings: model.recordings,
            details: { model.details(for: $0) },
            primary: model.primaryCopy,
            exporting: { model.exporting($0) },
            update: model.updateState,
            settings: model.settings,
            actions: actions)
    }

    private var capture: CaptureState {
        let phase: CaptureState.Phase =
            switch model.phase {
            case .idle: .ready
            case .starting: .starting
            case .recording: .recording
            case .stopping: .saving
            }
        return CaptureState(
            phase: phase, elapsed: model.elapsed, frames: model.progress.frames, bytes: model.bytes,
            droppedFrames: model.progress.droppedFrames,
            canToggle: model.phase != .starting && model.phase != .stopping && !model.updater.isRestarting,
            displays: model.displays, display: model.recordedDisplay)
    }

    private var actions: MenuActions {
        var actions = MenuActions()
        actions.toggleRecording = { model.toggle() }
        actions.chooseDisplay = { model.chooseDisplay($0) }
        actions.play = { model.play($0, $1) }
        actions.reveal = { model.reveal($0) }
        actions.appear = { model.want($0) }
        actions.openFolder = { model.openFolder() }
        actions.quit = { NSApplication.shared.terminate(nil) }
        actions.openScreenRecordingSettings = { model.openScreenRecordingSettings() }
        actions.dismissNotice = { model.dismissNotice() }
        actions.setPlaySpeed = { model.playSpeed = $0 }
        actions.setOpensAtLogin = { model.setOpensAtLogin($0) }
        actions.setChecksAutomatically = { model.releaseUpdater.checksAutomatically = $0 }
        actions.setAppearance = { model.appearance = $0 }
        actions.setLogsWindowTitles = { model.logsWindowTitles = $0 }
        actions.setLayout = { model.clipLayout = $0 }
        actions.update = model.updateActions
        return actions
    }
}

/// What the panel's buttons do. Every one does nothing unless set, so a tool can draw the
/// panel without playing, recording or opening anything.
package struct MenuActions {
    package var toggleRecording: @MainActor () -> Void = {}
    package var chooseDisplay: @MainActor (UInt32) -> Void = { _ in }
    package var play: @MainActor (Recording, RecordingLibrary.Copy.Kind) -> Void = { _, _ in }
    package var reveal: @MainActor (Recording) -> Void = { _ in }
    /// A clip came into view: its picture and context are read then, not for the whole library.
    package var appear: @MainActor (Recording) -> Void = { _ in }
    package var openFolder: @MainActor () -> Void = {}
    package var quit: @MainActor () -> Void = {}
    package var openScreenRecordingSettings: @MainActor () -> Void = {}
    package var dismissNotice: @MainActor () -> Void = {}
    package var setPlaySpeed: @MainActor (ShareExporter.Speed) -> Void = { _ in }
    package var setOpensAtLogin: @MainActor (Bool) -> Void = { _ in }
    package var setChecksAutomatically: @MainActor (Bool) -> Void = { _ in }
    package var setAppearance: @MainActor (AppearanceChoice) -> Void = { _ in }
    package var setLogsWindowTitles: @MainActor (Bool) -> Void = { _ in }
    package var setLayout: @MainActor (ClipLayout) -> Void = { _ in }
    package var update = UpdateActions()

    package init() {}
}

package struct UpdateActions {
    package var check: @MainActor () -> Void = {}
    package var restart: @MainActor () -> Void = {}
    /// Dev builds: opens the build log.
    package var showLog: (@MainActor () -> Void)?

    package init() {}
}

/// The whole window, in two panes: capturing on the left (or Preferences, behind the
/// gear), the clips on the right. Plain values and closures only.
package struct MenuPanel: View {
    package static let width: CGFloat = 584
    package static let height: CGFloat = 470
    static let captureWidth: CGFloat = 232

    let capture: CaptureState
    let preview: CGImage?
    let notice: RecorderModel.Notice?
    let recordings: [Recording]
    let details: (Recording) -> ClipDetails
    let primary: RecordingLibrary.Copy.Kind
    let exporting: (Recording) -> (kind: RecordingLibrary.Copy.Kind, fraction: Double)?
    let update: UpdateState?
    let settings: MenuSettings
    let actions: MenuActions
    /// A clip to draw as if the pointer were over it.
    let hovered: Recording.ID?
    /// Where the left pane starts: a tool can draw Preferences.
    let startsInPreferences: Bool
    @State private var showsPreferences: Bool

    package init(
        capture: CaptureState,
        preview: CGImage? = nil,
        notice: RecorderModel.Notice? = nil,
        recordings: [Recording],
        details: @escaping (Recording) -> ClipDetails = { _ in ClipDetails() },
        primary: RecordingLibrary.Copy.Kind = .standard,
        exporting: @escaping (Recording) -> (kind: RecordingLibrary.Copy.Kind, fraction: Double)? = { _ in nil },
        update: UpdateState?,
        settings: MenuSettings,
        actions: MenuActions = MenuActions(),
        hovered: Recording.ID? = nil,
        showsPreferences: Bool = false
    ) {
        self.capture = capture
        self.preview = preview
        self.notice = notice
        self.recordings = recordings
        self.details = details
        self.primary = primary
        self.exporting = exporting
        self.update = update
        self.settings = settings
        self.actions = actions
        self.hovered = hovered
        startsInPreferences = showsPreferences
        _showsPreferences = State(initialValue: showsPreferences)
    }

    package var body: some View {
        HStack(spacing: 0) {
            Group {
                if showsPreferences {
                    PreferencesPane(update: update, settings: settings, actions: actions) { showsPreferences = false }
                } else {
                    CapturePane(
                        state: capture, preview: preview, update: update, settings: settings, actions: actions
                    ) { showsPreferences = true }
                }
            }
            .padding(14)
            .frame(width: Self.captureWidth)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Palette.pane)
            Rectangle().fill(Palette.line).frame(width: 1)
            ClipsPane(
                notice: notice, clips: clips, layout: settings.layout, actions: actions,
                hovered: hovered, summary: recordings.isEmpty ? nil : summary)
        }
        .frame(width: Self.width, height: Self.height)
        // The menu-bar panel (MenuBarExtra, window style) is clear glass on macOS 27: without
        // a fill of its own, whatever is behind it shows through the panel and its text, about
        // half in light mode and nearly all in dark. `containerBackground(for: .window)` does
        // not reach that panel. The panel's own mask keeps the rounded corners. Measured in
        // research/2026-12-01/menu-panel-opacity.
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var clips: [Clip] {
        recordings.map { Clip(recording: $0, details: details($0), export: exporting($0), primary: primary) }
    }

    /// "9 clips · 1.05 GB": how many, and the masters' total size.
    package var summary: String {
        let count = recordings.count == 1 ? "1 clip" : "\(recordings.count) clips"
        return "\(count) · \(Format.size(recordings.reduce(0) { $0 + $1.bytes }))"
    }

    /// Everything a person would read in the panel, for a tool that checks it without a screen.
    package var labels: [String] {
        var lines = ["== left pane"]
        lines += startsInPreferences
            ? PreferencesPane.labels(update: update, settings: settings)
            : CapturePane.labels(state: capture, update: update, settings: settings, preview: preview != nil)
        lines += ["== right pane", ClipsPane.headerLabel(layout: settings.layout, summary: recordings.isEmpty ? nil : summary)]
        if let notice { lines += ["notice: \(notice.text)"] }
        if recordings.isEmpty { lines += ClipsPane.emptyLabels }
        for clip in clips { lines += clip.labels }
        return lines
    }
}

/// The right pane: the clips header (grid or list, Finder), a notice when there is one,
/// and the clips.
struct ClipsPane: View {
    let notice: RecorderModel.Notice?
    let clips: [Clip]
    let layout: ClipLayout
    let actions: MenuActions
    let hovered: Recording.ID?
    let summary: String?

    static let title = "Clips"
    static let finderTitle = "Finder"
    static let finderHelp = "Open the recordings folder in Finder"

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 12)
                .frame(height: 40)
            Rectangle().fill(Palette.line).frame(height: 1)
            if let notice {
                NoticeCard(notice: notice, actions: actions)
                    .padding([.horizontal, .top], 10)
            }
            if clips.isEmpty {
                empty
            } else {
                ScrollView {
                    Group {
                        switch layout {
                        case .grid:
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                ForEach(clips, id: \.recording.id) { clip in
                                    ClipCard(clip: clip, actions: actions(for: clip), hovering: clip.recording.id == hovered)
                                }
                            }
                        case .list:
                            LazyVStack(spacing: 2) {
                                ForEach(clips, id: \.recording.id) { clip in
                                    ClipRow(clip: clip, actions: actions(for: clip), hovering: clip.recording.id == hovered)
                                }
                            }
                        }
                    }
                    .padding(10)
                }
                .scrollIndicators(.automatic)
            }
        }
    }

    private func actions(for clip: Clip) -> ClipActions {
        let recording = clip.recording
        return ClipActions(
            play: { actions.play(recording, $0) }, reveal: { actions.reveal(recording) }, appear: { actions.appear(recording) })
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(Self.title)
                .textCase(.uppercase)
                .font(.subheadline.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            LayoutSwitch(layout: layout, choose: actions.setLayout)
            if let summary {
                Text(summary)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                actions.openFolder()
            } label: {
                Label(Self.finderTitle, systemImage: "folder")
            }
            .buttonStyle(.borderless)
            .font(.callout.weight(.medium))
            .foregroundStyle(Palette.length)
            .help(Self.finderHelp)
        }
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: "film.stack")
                .font(.title)
                .foregroundStyle(.tertiary)
            Text(Self.emptyTitle).font(.headline)
            Text(Self.emptyText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    static let emptyTitle = "No clips yet"
    static let emptyText = "Press Record. Each recording shows up here, with a picture and the apps you used."
    static var emptyLabels: [String] { ["empty: \(emptyTitle) / \(emptyText)"] }

    static func headerLabel(layout: ClipLayout, summary: String?) -> String {
        "header: \(title.uppercased()) [\(layout == .grid ? "grid" : "list")] \(summary ?? ""); button: \(finderTitle) (help: \(finderHelp))"
    }
}

/// Grid or list, as two icons on a small track.
struct LayoutSwitch: View {
    let layout: ClipLayout
    let choose: @MainActor (ClipLayout) -> Void

    var body: some View {
        HStack(spacing: 2) {
            option(.grid, "square.grid.2x2", "Show clips as a grid")
            option(.list, "list.bullet", "Show clips as a list")
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.well))
    }

    private func option(_ choice: ClipLayout, _ symbol: String, _ help: String) -> some View {
        Button {
            choose(choice)
        } label: {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .frame(width: 24, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(layout == choice ? Palette.wellSelection : Color.clear)
                        .shadow(color: .black.opacity(layout == choice ? 0.12 : 0), radius: 1, y: 0.5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(layout == choice ? Color.primary : Color.secondary)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(layout == choice ? .isSelected : [])
    }
}

private struct NoticeCard: View {
    let notice: RecorderModel.Notice
    let actions: MenuActions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(notice.text)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            .font(.callout)
            HStack {
                if notice.needsPermission {
                    Button("Open Settings") { actions.openScreenRecordingSettings() }
                    Button("Quit OneHertz") { actions.quit() }
                }
                Button("Dismiss") { actions.dismissNotice() }
            }
            .controlSize(.small)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.orange.opacity(0.12)))
    }
}

enum Format {
    /// 0:07, 12:34, 1:02:03
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let (hours, minutes, secs) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }

    static func size(_ bytes: Int) -> String {
        Int64(bytes).formatted(.byteCount(style: .file))
    }

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }
}
