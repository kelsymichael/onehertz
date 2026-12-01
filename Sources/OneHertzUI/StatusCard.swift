import OneHertzCore
import SwiftUI

/// A display that can be recorded, as the header's picker names it.
package struct DisplayChoice: Equatable, Identifiable, Sendable {
    package let id: UInt32
    package let name: String

    package init(id: UInt32, name: String) {
        self.id = id
        self.name = name
    }
}

/// The card at the top: what the recorder is doing, which display it records, and the
/// Record button. It takes plain values, so a tool can draw it in any state.
package struct StatusCard: View {
    package struct Content: Equatable {
        package enum Tone: Equatable {
            case ready, busy, recording
        }

        package var tone: Tone
        package var title: String
        /// The line under the title, as a person reads it.
        package var detail: String
        package var isRecording: Bool
        package var canToggle: Bool
        /// The displays that can be recorded. With more than one, and the recorder idle,
        /// the display's name in the detail line is a picker.
        package var displays: [DisplayChoice]
        /// The display the next recording uses.
        package var display: DisplayChoice?

        package init(
            tone: Tone, title: String, detail: String, isRecording: Bool, canToggle: Bool,
            displays: [DisplayChoice] = [], display: DisplayChoice? = nil
        ) {
            self.tone = tone
            self.title = title
            self.detail = detail
            self.isRecording = isRecording
            self.canToggle = canToggle
            self.displays = displays
            self.display = display
        }

        package var recordTitle: String { isRecording ? "Stop" : "Record" }
        package var recordHelp: String { isRecording ? "Stop recording (⌘R)" : "Start recording (⌘R)" }
        package var showsDisplayPicker: Bool { !isRecording && canToggle && displays.count > 1 && display != nil }
        package static let rate = "1 frame/sec"
        package static let displayHelp = "Choose which display to record"

        /// What a person reads, for a tool that checks it without a screen.
        package var labels: [String] {
            var lines = ["title: \(title)", "detail: \(detail)"]
            if showsDisplayPicker {
                lines.append("display picker (help: \(Self.displayHelp)):")
                lines += displays.map { "  \($0.id == display?.id ? "✓" : " ") \($0.name)" }
            }
            lines.append("button: \(recordTitle)\(canToggle ? "" : " (dimmed)"); help: \(recordHelp)")
            return lines
        }
    }

    let content: Content
    let toggle: @MainActor () -> Void
    let chooseDisplay: @MainActor (UInt32) -> Void

    package init(content: Content, toggle: @escaping @MainActor () -> Void, chooseDisplay: @escaping @MainActor (UInt32) -> Void) {
        self.content = content
        self.toggle = toggle
        self.chooseDisplay = chooseDisplay
    }

    package var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(content.title)
                        .font(.title3.weight(.semibold))
                }
                detailLine
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(content.recordTitle) { toggle() }
                .buttonStyle(RecordButtonStyle(isRecording: content.isRecording))
                .disabled(!content.canToggle)
                .keyboardShortcut("r", modifiers: .command)
                .help(content.recordHelp)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.edge))
    }

    @ViewBuilder
    private var detailLine: some View {
        if content.showsDisplayPicker, let display = content.display {
            HStack(spacing: 3) {
                Text("\(Content.rate) ·")
                    .fixedSize()
                Menu {
                    Picker("Display", selection: Binding(get: { display.id }, set: { chooseDisplay($0) })) {
                        ForEach(content.displays) { Text($0.name).tag($0.id) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    HStack(spacing: 3) {
                        Text(display.name)
                            .truncationMode(.middle)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.semibold))
                            .imageScale(.small)
                    }
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .help(Content.displayHelp)
            }
        } else {
            Text(content.detail)
        }
    }

    private var dotColor: Color {
        switch content.tone {
        case .ready: .green
        case .busy: .orange
        case .recording: .red
        }
    }
}

/// Record: a dark button on a light window and a light one on a dark window, with a red dot.
/// Stop: red, with a white square.
struct RecordButtonStyle: ButtonStyle {
    let isRecording: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 7) {
            if isRecording {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(.white)
                    .frame(width: 8, height: 8)
            } else {
                Circle()
                    .fill(.red)
                    .frame(width: 8, height: 8)
            }
            configuration.label
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(isRecording ? Color.white : Palette.onPrimary)
        .padding(.horizontal, 14)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isRecording ? Color.red : Color.primary))
        .opacity(configuration.isPressed ? 0.8 : isEnabled ? 1 : 0.45)
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
