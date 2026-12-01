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
            status: status,
            notice: model.notice,
            recordings: model.recordings,
            primary: model.primaryCopy,
            exporting: { model.exporting($0) },
            update: model.updateState,
            settings: model.settings,
            actions: actions)
    }

    private var status: StatusCard.Content {
        let display = model.recordedDisplay
        let idle = StatusCard.Content.rate + (display.map { " · \($0.name)" } ?? "")
        let canToggle = model.phase != .starting && model.phase != .stopping && !model.updater.isRestarting
        let tone: StatusCard.Content.Tone
        let title: String
        let detail: String
        switch model.phase {
        case .idle: (tone, title, detail) = (.ready, "Ready to Capture", idle)
        case .starting: (tone, title, detail) = (.busy, "Starting…", idle)
        case .recording: (tone, title, detail) = (.recording, "Recording", recordingDetail)
        case .stopping: (tone, title, detail) = (.busy, "Saving…", recordingDetail)
        }
        return StatusCard.Content(
            tone: tone, title: title, detail: detail, isRecording: model.isRecording, canToggle: canToggle,
            displays: model.displays, display: display)
    }

    private var recordingDetail: String {
        var parts = [Format.clock(model.elapsed), "\(model.progress.frames) frames", Format.size(model.bytes)]
        if model.progress.droppedFrames > 0 { parts.append("\(model.progress.droppedFrames) dropped") }
        return parts.joined(separator: " · ")
    }

    private var actions: MenuActions {
        var actions = MenuActions()
        actions.toggleRecording = { model.toggle() }
        actions.chooseDisplay = { model.chooseDisplay($0) }
        actions.play = { model.play($0, $1) }
        actions.reveal = { model.reveal($0) }
        actions.openFolder = { model.openFolder() }
        actions.quit = { NSApplication.shared.terminate(nil) }
        actions.openScreenRecordingSettings = { model.openScreenRecordingSettings() }
        actions.dismissNotice = { model.dismissNotice() }
        actions.setPlaySpeed = { model.playSpeed = $0 }
        actions.setOpensAtLogin = { model.setOpensAtLogin($0) }
        actions.setChecksAutomatically = { model.releaseUpdater.checksAutomatically = $0 }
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
    package var openFolder: @MainActor () -> Void = {}
    package var quit: @MainActor () -> Void = {}
    package var openScreenRecordingSettings: @MainActor () -> Void = {}
    package var dismissNotice: @MainActor () -> Void = {}
    package var setPlaySpeed: @MainActor (ShareExporter.Speed) -> Void = { _ in }
    package var setOpensAtLogin: @MainActor (Bool) -> Void = { _ in }
    package var setChecksAutomatically: @MainActor (Bool) -> Void = { _ in }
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

/// The whole window: the status card, a notice when there is one, the recordings, and the
/// footer. Plain values and closures only.
package struct MenuPanel: View {
    package static let width: CGFloat = 360
    /// Rows shown before the list scrolls. Past it, half a row more shows there is more.
    static let visibleRows = 6
    static let rowSpacing: CGFloat = 2

    let status: StatusCard.Content
    let notice: RecorderModel.Notice?
    let recordings: [Recording]
    let primary: RecordingLibrary.Copy.Kind
    let exporting: (Recording) -> (kind: RecordingLibrary.Copy.Kind, fraction: Double)?
    let update: UpdateState?
    let settings: MenuSettings
    let actions: MenuActions
    /// A row to draw as if the pointer were over it.
    let hovered: Recording.ID?

    package init(
        status: StatusCard.Content,
        notice: RecorderModel.Notice? = nil,
        recordings: [Recording],
        primary: RecordingLibrary.Copy.Kind = .standard,
        exporting: @escaping (Recording) -> (kind: RecordingLibrary.Copy.Kind, fraction: Double)? = { _ in nil },
        update: UpdateState?,
        settings: MenuSettings,
        actions: MenuActions = MenuActions(),
        hovered: Recording.ID? = nil
    ) {
        self.status = status
        self.notice = notice
        self.recordings = recordings
        self.primary = primary
        self.exporting = exporting
        self.update = update
        self.settings = settings
        self.actions = actions
        self.hovered = hovered
    }

    package var body: some View {
        VStack(spacing: 0) {
            StatusCard(content: status, toggle: actions.toggleRecording, chooseDisplay: actions.chooseDisplay)
                .padding(12)
            if let notice {
                NoticeCard(notice: notice, actions: actions)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
            }
            Divider()
            recentHeader
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 4)
            list
            Divider()
            MenuFooter(update: update, settings: settings, actions: actions)
                .padding(.horizontal, 16)
                .frame(height: 40)
        }
        .frame(width: Self.width)
    }

    private var recentHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(Self.recentTitle)
                .textCase(.uppercase)
                .font(.subheadline.weight(.semibold))
                .tracking(0.5)
            Spacer()
            if !recordings.isEmpty {
                Text(summary).monospacedDigit().font(.subheadline)
            }
        }
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var list: some View {
        if recordings.isEmpty {
            Text(Self.emptyText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 14)
        } else {
            ScrollView {
                LazyVStack(spacing: Self.rowSpacing) {
                    ForEach(recordings) { recording in
                        RecordingRow(
                            recording: recording,
                            export: exporting(recording),
                            primary: primary,
                            hovering: recording.id == hovered,
                            play: { actions.play(recording, $0) },
                            reveal: { actions.reveal(recording) })
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
            .scrollIndicators(.automatic)
            .frame(height: listHeight)
        }
    }

    /// Whole rows up to `visibleRows`; past it, half a row more, so the cut shows the list scrolls.
    private var listHeight: CGFloat {
        let pitch = RecordingRow.height + Self.rowSpacing
        guard recordings.count > Self.visibleRows else {
            return CGFloat(recordings.count) * pitch - Self.rowSpacing + 8
        }
        return (CGFloat(Self.visibleRows) + 0.5) * pitch
    }

    package static let recentTitle = "Recent"
    package static let emptyText = "No recordings yet. Press Record to start."

    /// "9 recordings · 1.05 GB": how many, and the masters' total size.
    package var summary: String {
        let count = recordings.count == 1 ? "1 recording" : "\(recordings.count) recordings"
        return "\(count) · \(Format.size(recordings.reduce(0) { $0 + $1.bytes }))"
    }

    /// Everything a person would read in the panel, for a tool that checks it without a screen.
    package var labels: [String] {
        var lines = ["== status card"] + status.labels
        if let notice { lines += ["== notice", notice.text] }
        lines += ["== list", "\(Self.recentTitle.uppercased())  \(recordings.isEmpty ? "" : summary)"]
        if recordings.isEmpty { lines.append(Self.emptyText) }
        for recording in recordings {
            lines += RecordingRow.labels(
                for: RecordingRow(recording: recording, export: exporting(recording), primary: primary, play: { _ in }, reveal: {}))
        }
        lines += ["== footer", "button: \(MenuFooter.folderTitle); help: \(MenuFooter.folderHelp)", "menu: \(MenuFooter.settingsTitle)"]
        lines += settings.labels.map { "  " + $0 }
        if let update { lines += update.labels }
        lines.append("button: Quit (⌘Q)")
        return lines
    }
}

extension RecordingRow {
    /// One row as a person reads it, its menus included.
    package static func labels(for row: RecordingRow) -> [String] {
        var lines = ["row: \(row.title)", "  detail: \(row.detail)"]
        if !row.metaHelp.isEmpty { lines.append("  detail help: \(row.metaHelp)") }
        if !row.recording.isInProgress {
            if row.export != nil {
                lines.append("  play button: making a copy; help: \(row.help(for: row.primary))")
            } else {
                lines.append("  play button: play; help: \(row.help(for: row.primary))")
            }
            lines.append("  on hover: share menu (help: \(shareHelp)), folder (help: \(revealHelp))")
            for section in row.copyMenu.sections {
                lines.append("    \(section.title)")
                for item in section.items {
                    lines.append("      \(item.title)  (help: \(row.help(for: item.kind)))")
                }
            }
            lines.append("  right-click: \(playTitle), the share items, \(revealHelp)")
        } else {
            lines.append("  on hover: folder (help: \(revealHelp)); right-click: \(revealHelp)")
        }
        return lines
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
