import OneHertzCore
import SwiftUI

/// A display that can be recorded, as the display picker names it.
package struct DisplayChoice: Equatable, Identifiable, Sendable {
    package let id: UInt32
    package let name: String

    package init(id: UInt32, name: String) {
        self.id = id
        self.name = name
    }
}

/// The values that change every second of a recording: how far it has got and the newest
/// frame. The app hands `MenuPanel` a closure that reads them, and only the views that show
/// them call it, so the model's once-a-second writes redraw those views alone, not the
/// clips and the overview.
package struct LiveCapture {
    package var elapsed: TimeInterval
    package var frames: Int
    package var bytes: Int
    package var droppedFrames: Int
    package var preview: CGImage?

    package init(elapsed: TimeInterval = 0, frames: Int = 0, bytes: Int = 0, droppedFrames: Int = 0, preview: CGImage? = nil) {
        self.elapsed = elapsed
        self.frames = frames
        self.bytes = bytes
        self.droppedFrames = droppedFrames
        self.preview = preview
    }
}

/// What the capture pane shows about the recorder, as plain values, so a tool can draw it
/// in any state.
package struct CaptureState: Equatable {
    package enum Phase: Equatable {
        case ready, starting, recording, paused, saving
    }

    package var phase: Phase
    /// Seconds recorded so far.
    package var elapsed: TimeInterval
    package var frames: Int
    package var bytes: Int
    package var droppedFrames: Int
    package var canToggle: Bool
    /// The displays that can be recorded. With more than one, and the recorder idle, the
    /// display button is a picker.
    package var displays: [DisplayChoice]
    /// The display the next recording uses, or the one being recorded.
    package var display: DisplayChoice?

    package init(
        phase: Phase, elapsed: TimeInterval = 0, frames: Int = 0, bytes: Int = 0, droppedFrames: Int = 0,
        canToggle: Bool = true, displays: [DisplayChoice] = [], display: DisplayChoice? = nil
    ) {
        self.phase = phase
        self.elapsed = elapsed
        self.frames = frames
        self.bytes = bytes
        self.droppedFrames = droppedFrames
        self.canToggle = canToggle
        self.displays = displays
        self.display = display
    }

    /// This state with a recording's live values in place of its own.
    func with(_ live: LiveCapture) -> CaptureState {
        var state = self
        state.elapsed = live.elapsed
        state.frames = live.frames
        state.bytes = live.bytes
        state.droppedFrames = live.droppedFrames
        return state
    }

    /// A recording exists and is not closed: recording, paused or being saved.
    package var isRecording: Bool { phase == .recording || phase == .paused || phase == .saving }
    package var isPaused: Bool { phase == .paused }
    /// Pause and Resume are offered while a recording runs or is paused.
    package var offersPause: Bool { phase == .recording || phase == .paused }
    package var pauseTitle: String { isPaused ? "Resume" : "Pause" }
    package var pauseHelp: String {
        isPaused
            ? "Go on recording into the same clip"
            : "Stop capturing for a while and keep this clip open. Nothing is recorded while paused."
    }
    package var recordTitle: String { isRecording ? "Stop Capture" : "Record" }
    package var recordHelp: String { isRecording ? "Stop recording (⌘R)" : "Start recording (⌘R)" }
    package var choosesDisplay: Bool { !isRecording && canToggle && displays.count > 1 && display != nil }
    package static let rate = "1 frame / sec"
    package static let rateHelp = "OneHertz captures the whole display once a second, at full resolution."
    package static let displayHelp = "Choose which display to record"

    /// The status beside the app's name: "Ready", "Recording", "Saving…".
    package var status: String {
        switch phase {
        case .ready: "Ready"
        case .starting: "Starting…"
        case .recording: "Recording"
        case .paused: "Paused"
        case .saving: "Saving…"
        }
    }

    /// "12:34 · 754 frames · 9.4 MB", while recording.
    package var progress: String {
        var parts = [Format.clock(elapsed), "\(frames) frames", Format.size(bytes)]
        if droppedFrames > 0 { parts.append("\(droppedFrames) dropped") }
        return parts.joined(separator: " · ")
    }

    /// How long the copy of what has been recorded so far plays at `speed`: "12 s video".
    package func video(at speed: ShareExporter.Speed) -> String {
        let seconds = RecordingLibrary.Copy.Kind.share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight)
            .seconds(masterFrames: max(frames, Int(elapsed)))
        return "\(RecordingLibrary.lengthLabel(seconds: seconds)) video"
    }
}

/// The left pane: the app's name and the gear, the preview, Record, the display, the rate
/// and the speed, and how much faster the copies play.
/// The capture pane, reading the live values itself when it is given them: this view, not
/// the panel around it, is what the model's once-a-second writes redraw.
struct LiveCapturePane: View {
    let state: CaptureState
    let preview: CGImage?
    let live: (@MainActor () -> LiveCapture)?
    let update: UpdateState?
    let settings: MenuSettings
    let actions: MenuActions
    var opensWindow = false
    let openPreferences: () -> Void

    var body: some View {
        let now = live?()
        CapturePane(
            state: now.map { state.with($0) } ?? state, preview: now.map(\.preview) ?? preview, update: update,
            settings: settings, actions: actions, opensWindow: opensWindow, openPreferences: openPreferences)
    }
}

struct CapturePane: View {
    let state: CaptureState
    let preview: CGImage?
    let update: UpdateState?
    let settings: MenuSettings
    let actions: MenuActions
    /// Under the menu-bar item: a button that opens the window.
    var opensWindow = false
    let openPreferences: () -> Void

    static let windowHelp = "Open OneHertz in a window you can move, resize and keep open (⌘O)"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            PreviewCard(state: state, image: preview, speed: settings.playSpeed)
            HStack(spacing: 8) {
                Button(state.recordTitle) { actions.toggleRecording() }
                    .buttonStyle(RecordButtonStyle(isRecording: state.isRecording))
                    .disabled(!state.canToggle)
                    .keyboardShortcut("r", modifiers: .command)
                    .help(state.recordHelp)
                if state.offersPause { PauseButton(state: state, height: 36, action: actions.togglePause) }
            }
            DisplayButton(state: state, choose: actions.chooseDisplay)
            VStack(alignment: .leading, spacing: 7) {
                row("Every") {
                    Text("1 second")
                        .help(CaptureState.rateHelp)
                }
                row(MenuSettings.speedTitle) {
                    Text("1 hr → \(MenuSettings.hourPlays(at: settings.playSpeed))")
                        .monospacedDigit()
                }
                Picker(MenuSettings.speedTitle, selection: Binding(
                    get: { settings.playSpeed }, set: { actions.setPlaySpeed($0) })
                ) {
                    ForEach(ShareExporter.Speed.allCases, id: \.self) { Text("\($0.rawValue)×").tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .frame(maxWidth: .infinity)
                .help("How fast the play button's copy plays: an hour plays in \(MenuSettings.hourPlays(at: settings.playSpeed))")
            }
            .font(.callout)
            Spacer(minLength: 0)
            if let update, update.status.isWorthShowing {
                UpdateStatusView(update: update, actions: actions.update)
                    .font(.callout)
                    .buttonStyle(.borderless)
                    .lineLimit(1)
            }
            footer
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(dotColor)
                .frame(width: 9, height: 9)
                .accessibilityHidden(true)
            // One line each: with the window button beside the gear, "Recording" has less room.
            Text("OneHertz")
                .font(.headline)
                .lineLimit(1)
                .fixedSize()
            Text(state.status)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if opensWindow {
                Button {
                    actions.openWindow()
                } label: {
                    Image(systemName: "macwindow")
                        .font(.body)
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .keyboardShortcut("o", modifiers: .command)
                .help(Self.windowHelp)
                .accessibilityLabel("Open Window")
            }
            Button {
                openPreferences()
            } label: {
                Image(systemName: "gearshape")
                    .font(.body)
                    .frame(width: 24, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .keyboardShortcut(",", modifiers: .command)
            .help("Preferences (⌘,)")
            .accessibilityLabel("Preferences")
        }
    }

    /// A setting's name on the left and its value on the right.
    private func row(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            content()
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            Divider()
            HStack {
                Text("\(settings.playSpeed.rawValue)× faster")
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
                    .help("An hour plays in \(MenuSettings.hourPlays(at: settings.playSpeed))")
                Spacer()
                Button("Quit") { actions.quit() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .keyboardShortcut("q")
            }
            .font(.callout)
        }
    }

    private var dotColor: Color {
        switch state.phase {
        case .ready: .green
        case .starting, .saving, .paused: .orange
        case .recording: .red
        }
    }

    static func labels(state: CaptureState, update: UpdateState?, settings: MenuSettings, preview: Bool, opensWindow: Bool = false) -> [String] {
        var lines = ["header: OneHertz \(state.status); \(opensWindow ? "button: Open Window (help: \(windowHelp)); " : "")button: Preferences (⌘,)"]
        lines += PreviewCard.labels(state: state, speed: settings.playSpeed, hasImage: preview)
        lines.append("button: \(state.recordTitle)\(state.canToggle ? "" : " (dimmed)"); help: \(state.recordHelp)")
        lines += PauseButton.labels(state: state)
        if state.choosesDisplay {
            lines.append("display picker (help: \(CaptureState.displayHelp)):")
            lines += state.displays.map { "  \($0.id == state.display?.id ? "✓" : " ") \($0.name)" }
        } else if let display = state.display {
            lines.append("display: \(display.name)")
        }
        lines.append("Every: 1 second")
        lines.append("\(MenuSettings.speedTitle): " + ShareExporter.Speed.allCases.map { $0 == settings.playSpeed ? "[\($0.rawValue)×]" : "\($0.rawValue)×" }.joined(separator: " "))
        if let update, update.status.isWorthShowing { lines += update.labels }
        lines += ["footer: \(settings.playSpeed.rawValue)× faster; button: Quit (⌘Q)"]
        return lines
    }
}

/// The picture at the top of the capture pane. While recording it shows the newest frame,
/// the time recorded and how long the copy will play. At rest it shows the display that
/// will be recorded, drawn, not captured: a live picture would keep screen capture on.
struct PreviewCard: View {
    let state: CaptureState
    let image: CGImage?
    let speed: ShareExporter.Speed

    static let height: CGFloat = 112

    var body: some View {
        ZStack {
            Rectangle().fill(Palette.blank)
            if !state.isPaused, state.isRecording || state.phase == .starting, let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .overlay(Color.black.opacity(0.12))
            } else {
                ScreenSketch(name: state.display?.name ?? "Display")
                    .padding(.horizontal, 22)
                    .padding(.top, 32)
                    .padding(.bottom, 10)
            }
            VStack {
                HStack {
                    Pill {
                        HStack(spacing: 5) {
                            Circle().fill(liveDot).frame(width: 6, height: 6)
                            Text(leftText).monospacedDigit()
                        }
                    }
                    Spacer()
                    Pill {
                        Text(rightText).monospacedDigit().foregroundStyle(Palette.lengthOnPicture)
                    }
                }
                Spacer()
            }
            .padding(8)
        }
        .frame(height: Self.height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.edge))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(state: state, speed: speed))
    }

    private var liveDot: Color {
        switch state.phase {
        case .ready: .green
        case .starting, .saving, .paused: .orange
        case .recording: .red
        }
    }

    private var leftText: String {
        switch state.phase {
        case .ready: "Ready"
        case .starting: "0:00"
        case .recording, .saving: Format.clock(state.elapsed)
        case .paused: "Paused \(Format.clock(state.elapsed))"
        }
    }

    private var rightText: String {
        state.isRecording ? state.video(at: speed) : "1 hr → \(MenuSettings.hourPlays(at: speed))"
    }

    static func spoken(state: CaptureState, speed: ShareExporter.Speed) -> String {
        state.isPaused
            ? "Paused at \(Format.clock(state.elapsed)), \(state.video(at: speed))"
            : state.isRecording
            ? "Recording for \(Format.clock(state.elapsed)), \(state.video(at: speed))"
            : "Ready to record \(state.display?.name ?? "the display"). An hour plays in \(MenuSettings.hourPlays(at: speed))."
    }

    static func labels(state: CaptureState, speed: ShareExporter.Speed, hasImage: Bool) -> [String] {
        let card = PreviewCard(state: state, image: nil, speed: speed)
        let picture = state.isPaused ? "sketch of \(state.display?.name ?? "the display") (nothing is captured)"
            : state.isRecording ? (hasImage ? "newest frame" : "no frame yet") : "sketch of \(state.display?.name ?? "the display")"
        return ["preview: \(card.leftText) | \(card.rightText) | \(picture)"]
    }
}

/// A drawn screen: three window dots, the display's name and a few lines of "content".
struct ScreenSketch: View {
    let name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Circle().fill(Color(red: 0.98, green: 0.44, blue: 0.52).opacity(0.8)).frame(width: 6, height: 6)
                Circle().fill(Color(red: 0.98, green: 0.75, blue: 0.14).opacity(0.8)).frame(width: 6, height: 6)
                Circle().fill(Color(red: 0.2, green: 0.83, blue: 0.6).opacity(0.8)).frame(width: 6, height: 6)
                Text(name)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .padding(.leading, 4)
            }
            HStack(alignment: .top, spacing: 6) {
                RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.1)).frame(width: 28)
                VStack(alignment: .leading, spacing: 5) {
                    Capsule().fill(Color(red: 0.22, green: 0.74, blue: 0.97).opacity(0.55)).frame(width: 70, height: 3)
                    Capsule().fill(Color(red: 0.66, green: 0.33, blue: 0.97).opacity(0.5)).frame(width: 48, height: 3)
                    Capsule().fill(.white.opacity(0.2)).frame(width: 60, height: 3)
                    Spacer(minLength: 0)
                }
                .padding(6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.05)))
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.black.opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.15)))
        .accessibilityHidden(true)
    }
}

/// A small dark pill over a picture.
struct Pill<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .font(.subheadline.weight(.medium).monospaced())
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.pill))
    }
}

/// The display to record: a picker with more than one display while idle, otherwise its name.
struct DisplayButton: View {
    let state: CaptureState
    let choose: @MainActor (UInt32) -> Void

    var body: some View {
        if state.choosesDisplay, let display = state.display {
            Menu {
                Picker("Display", selection: Binding(get: { display.id }, set: { choose($0) })) {
                    ForEach(state.displays) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                face(display.name, chevron: true)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .help(CaptureState.displayHelp)
        } else {
            face(state.display?.name ?? "Main display", chevron: false)
                .help(state.isRecording ? "The display being recorded" : "The display OneHertz records")
        }
    }

    private func face(_ name: String, chevron: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "display")
                .foregroundStyle(.secondary)
            Text(name)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .opacity(chevron ? 1 : 0)
        }
        .font(.callout.weight(.medium))
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.edge))
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Pause, beside Stop Capture while a recording runs; Resume while it is paused. Pausing
/// stops the capture and keeps the clip open, so one sitting with breaks is one clip.
struct PauseButton: View {
    let state: CaptureState
    var height: CGFloat = 36
    /// Only the icon, for the strip.
    var isCompact = false
    let action: @MainActor () -> Void

    var body: some View {
        Button { action() } label: {
            HStack(spacing: 6) {
                Image(systemName: state.isPaused ? "play.fill" : "pause.fill").font(.paneFont(height > 30 ? 11 : 10))
                if !isCompact { Text(state.pauseTitle).font(.paneFont(height > 30 ? 13 : 12, .semibold)).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(state.isPaused ? Color.white : Color.primary)
            .padding(.horizontal, isCompact ? 0 : 12)
            .frame(minWidth: isCompact ? height + 4 : 0)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: height > 30 ? 10 : 8, style: .continuous)
                    .fill(state.isPaused ? Color.orange : Palette.well))
            .contentShape(RoundedRectangle(cornerRadius: height > 30 ? 10 : 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(state.pauseHelp)
        .accessibilityLabel(state.pauseTitle)
    }

    static func labels(state: CaptureState) -> [String] {
        state.offersPause ? ["button: \(state.pauseTitle); help: \(state.pauseHelp)"] : []
    }
}

/// Record: a dark button on a light window and a light one on a dark window, with a red dot.
/// Stop Capture: red, with a white square.
struct RecordButtonStyle: ButtonStyle {
    let isRecording: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            if isRecording {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(.white)
                    .frame(width: 9, height: 9)
            } else {
                Circle()
                    .fill(.red)
                    .frame(width: 9, height: 9)
            }
            configuration.label
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(isRecording ? Color.white : Palette.onPrimary)
        .frame(maxWidth: .infinity)
        .frame(height: 36)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isRecording ? Color.red : Color.primary))
        .opacity(configuration.isPressed ? 0.8 : isEnabled ? 1 : 0.45)
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
