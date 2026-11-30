import AppKit
import OneHertzCore
import SwiftUI

struct MenuView: View {
    private let model = RecorderModel.shared

    var body: some View {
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
            Button(model.isRecording ? "Stop" : "Record") { model.toggle() }
                .buttonStyle(.borderedProminent)
                .tint(model.isRecording ? .red : .accentColor)
                .disabled(model.phase == .starting || model.phase == .stopping || model.updater.isRestarting)
                .keyboardShortcut("r", modifiers: .command)
                .help(model.isRecording ? "Stop recording (⌘R)" : "Start recording (⌘R)")
        }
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
                    RecordingRow(recording: recording, model: model)
                }
            }
        }
    }
}

private struct RecordingRow: View {
    let recording: Recording
    let model: RecorderModel

    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(recording.created.map(Format.day) ?? recording.name)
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
                ForEach([60, 120], id: \.self) { rate in
                    Button {
                        model.play(recording, framesPerSecond: rate)
                    } label: {
                        if model.isExporting(recording, framesPerSecond: rate) {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("\(rate)").monospacedDigit()
                        }
                    }
                    .help(recording.playbackRates.contains(rate)
                        ? "Play the \(rate) fps copy"
                        : "Make a \(rate) fps copy and play it")
                }
            }
            Button {
                model.reveal(recording)
            } label: {
                Image(systemName: "folder")
                    .accessibilityLabel("Show in Finder")
            }
            .help("Show in Finder")
        }
        .controlSize(.small)
    }

    private var detail: String {
        if recording.isInProgress { return "Recording… · \(Format.size(recording.bytes))" }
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
