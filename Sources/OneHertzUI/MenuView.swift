import AppKit
import OneHertzCore
import SwiftUI

package struct MenuView: View {
    private let model: RecorderModel

    package init(model: RecorderModel = .shared) {
        self.model = model
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let notice = model.notice {
                NoticeView(notice: notice, model: model)
            }
            Divider()
            recent
            Divider()
            if model.updater.isAvailable {
                UpdateView(updater: model.updater)
            } else if model.releaseUpdater.isAvailable {
                ReleaseUpdateView(updater: model.releaseUpdater)
            }
            HStack {
                Button("Open Recordings Folder") { model.openFolder() }
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .buttonStyle(.link)
            .font(.callout)
        }
        .padding(14)
        .frame(width: 340)
        .onAppear { model.refresh() }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Circle()
                .fill(model.isRecording ? Color.red : Color.secondary.opacity(0.35))
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Spacer()
            Button(recordTitle) { model.toggle() }
                .buttonStyle(.borderedProminent)
                .tint(model.isRecording ? .red : .accentColor)
                .disabled(model.phase == .starting || model.phase == .stopping || model.updater.isRestarting)
                .keyboardShortcut("r", modifiers: .command)
                .help(recordHelp)
        }
    }

    private var recordTitle: String { model.isRecording ? "Stop" : "Record" }
    private var recordHelp: String { model.isRecording ? "Stop recording (⌘R)" : "Start recording (⌘R)" }

    /// The menu's own text outside the rows, for a tool that checks it without a screen.
    package var labels: [String] {
        [title, detail, recordTitle, recordHelp, "Recent", "Open Recordings Folder", "Quit"]
    }

    private var title: String {
        switch model.phase {
        case .idle: "Ready"
        case .starting: "Starting…"
        case .recording: "Recording"
        case .stopping: "Saving…"
        }
    }

    private var detail: String {
        guard model.isRecording else { return "One full-resolution frame per second" }
        var parts = [Format.clock(model.elapsed), "\(model.progress.frames) frames", Format.size(model.bytes)]
        if model.progress.droppedFrames > 0 { parts.append("\(model.progress.droppedFrames) dropped") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var recent: some View {
        Text("Recent").font(.caption).foregroundStyle(.secondary)
        if model.recordings.isEmpty {
            Text("No recordings yet.").font(.callout).foregroundStyle(.secondary)
        } else {
            VStack(spacing: 8) {
                ForEach(model.recordings) { recording in
                    RecordingRow(
                        recording: recording,
                        export: model.exporting(recording),
                        play: { model.play(recording, $0) },
                        reveal: { model.reveal(recording) })
                }
            }
        }
    }
}

/// One recording in the list. It takes plain values and closures, not the model, so a tool
/// can draw it in any state.
package struct RecordingRow: View {
    package let recording: Recording
    /// The copy being made of this recording and how far it has got (0 to 1), if any.
    package let export: (kind: RecordingLibrary.Copy.Kind, fraction: Double)?
    let play: (RecordingLibrary.Copy.Kind) -> Void
    let reveal: () -> Void

    package init(
        recording: Recording,
        export: (kind: RecordingLibrary.Copy.Kind, fraction: Double)?,
        play: @escaping (RecordingLibrary.Copy.Kind) -> Void,
        reveal: @escaping () -> Void
    ) {
        self.recording = recording
        self.export = export
        self.play = play
        self.reveal = reveal
    }

    package static let moreHelp = "Other speeds, and full-size copies"
    package static let revealHelp = "Show in Finder"

    package var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.callout)
                    .lineLimit(1)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if !recording.isInProgress {
                Button {
                    play(.standard)
                } label: {
                    if let export {
                        ProgressView(value: export.fraction)
                            .progressViewStyle(.circular)
                            .controlSize(.small)
                            .accessibilityLabel("Making a copy")
                    } else {
                        Image(systemName: "play.fill")
                            .accessibilityLabel("Play")
                    }
                }
                .disabled(export != nil)
                .help(help(for: .standard))
                Menu {
                    ForEach(copyMenu.sections, id: \.title) { section in
                        Section(section.title) {
                            ForEach(section.items, id: \.title) { item in
                                Button(item.title) { play(item.kind) }
                                    .help(help(for: item.kind))
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .accessibilityLabel("More copies")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(Self.moreHelp)
            }
            Button {
                reveal()
            } label: {
                Image(systemName: "folder")
                    .accessibilityLabel("Show in Finder")
            }
            .help(Self.revealHelp)
        }
        .controlSize(.small)
    }

    package var title: String {
        recording.created.map(Format.day) ?? recording.name
    }

    /// The menu behind the ellipsis button. A recording that was not closed cleanly has no
    /// frame count to name the lengths by.
    package var copyMenu: CopyMenu {
        CopyMenu(masterFrames: recording.summary?.frames)
    }

    package func help(for kind: RecordingLibrary.Copy.Kind) -> String {
        let made = recording.playable.contains(kind)
        switch kind {
        case .share(let speed, let height):
            return made ? "Play the \(height)p copy at \(speed.rawValue)×" : "Make a small \(height)p copy at \(speed.rawValue)× and play it"
        case .original(let rate):
            return made ? "Play the full-size \(rate) fps copy" : "Make a full-size \(rate) fps copy and play it"
        }
    }

    package var detail: String {
        if recording.isInProgress { return "Recording… · \(Format.size(recording.bytes))" }
        if let export, case .share = export.kind {
            return "Making a copy… \(Int(export.fraction * 100))%"
        }
        guard let summary = recording.summary else { return "Not closed cleanly · \(Format.size(recording.bytes))" }
        return "\(Format.clock(summary.seconds)) · \(summary.frames) frames · \(Format.size(recording.bytes))"
    }
}

private struct NoticeView: View {
    let notice: RecorderModel.Notice
    let model: RecorderModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(notice.text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if notice.needsPermission {
                    Button("Open Settings") { model.openScreenRecordingSettings() }
                    Button("Quit OneHertz") { NSApplication.shared.terminate(nil) }
                }
                Button("Dismiss") { model.dismissNotice() }
            }
            .controlSize(.small)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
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
