import AppKit
import OneHertzCore
import SwiftUI

/// One recording in the list: a play button, the day it started and what it holds, and,
/// under the pointer, a share menu and a folder button. Right-click offers all of them.
///
/// It takes plain values and closures, not the model, so a tool can draw it in any state.
package struct RecordingRow: View {
    /// Every row is this tall, so the list can size itself to whole rows.
    package static let height: CGFloat = 46

    package let recording: Recording
    /// The copy being made of this recording and how far it has got (0 to 1), if any.
    package let export: (kind: RecordingLibrary.Copy.Kind, fraction: Double)?
    /// The copy the play button opens: a share copy at the speed chosen in Settings.
    package let primary: RecordingLibrary.Copy.Kind
    let play: (RecordingLibrary.Copy.Kind) -> Void
    let reveal: () -> Void
    @State private var isHovering: Bool

    /// `hovering` draws the row as if the pointer were over it, for a tool that cannot point.
    package init(
        recording: Recording,
        export: (kind: RecordingLibrary.Copy.Kind, fraction: Double)?,
        primary: RecordingLibrary.Copy.Kind = .standard,
        hovering: Bool = false,
        play: @escaping (RecordingLibrary.Copy.Kind) -> Void,
        reveal: @escaping () -> Void
    ) {
        self.recording = recording
        self.export = export
        self.primary = primary
        self.play = play
        self.reveal = reveal
        _isHovering = State(initialValue: hovering)
    }

    package static let shareHelp = "Share: other speeds, and full-size copies"
    package static let revealHelp = "Show in Finder"

    package var body: some View {
        HStack(spacing: 10) {
            leading
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                meta
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .help(metaHelp)
            }
            Spacer(minLength: 6)
            // Always laid out, so the text does not move when the pointer arrives.
            trailing
                .opacity(isHovering ? 1 : 0)
                .allowsHitTesting(isHovering)
        }
        .padding(.horizontal, 8)
        .frame(height: Self.height)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isHovering ? Palette.hover : Color.clear))
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onHover { isHovering = $0 }
        .contextMenu { contextMenu }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Self.revealHelp) { reveal() }
    }

    // MARK: Parts

    @ViewBuilder
    private var leading: some View {
        if recording.isInProgress {
            Image(systemName: "record.circle")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.red)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.well))
                .accessibilityLabel("Recording")
        } else {
            Button {
                play(primary)
            } label: {
                if let export {
                    ProgressView(value: export.fraction)
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                        .accessibilityLabel("Making a copy")
                } else {
                    Image(systemName: "play.fill")
                        .font(.subheadline.weight(.bold))
                        .accessibilityLabel("Play")
                }
            }
            .buttonStyle(PlayButtonStyle(highlighted: isHovering && export == nil))
            .disabled(export != nil)
            .help(help(for: primary))
        }
    }

    @ViewBuilder
    private var trailing: some View {
        HStack(spacing: 6) {
            if !recording.isInProgress {
                // A plain-style menu draws its label as it is, so it can look like the button beside it.
                Menu {
                    copyMenuItems
                } label: {
                    Chip(systemName: "square.and.arrow.up", isPressed: false)
                        .accessibilityLabel("Share")
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(Self.shareHelp)
            }
            Button {
                reveal()
            } label: {
                Image(systemName: "folder")
                    .accessibilityLabel(Self.revealHelp)
            }
            .buttonStyle(ChipButtonStyle())
            .help(Self.revealHelp)
        }
    }

    @ViewBuilder
    private var copyMenuItems: some View {
        ForEach(copyMenu.sections, id: \.title) { section in
            Section(section.title) {
                ForEach(section.items, id: \.title) { item in
                    Button(item.title) { play(item.kind) }
                        .help(help(for: item.kind))
                }
            }
        }
    }

    @ViewBuilder
    private var contextMenu: some View {
        if !recording.isInProgress {
            Button(Self.playTitle) { play(primary) }
                .disabled(export != nil)
            copyMenuItems
            Divider()
        }
        Button(Self.revealHelp) { reveal() }
    }

    package static let playTitle = "Play"

    // MARK: Text

    package var title: String {
        recording.created.map(Format.day) ?? recording.name
    }

    /// The menu behind the share button. A recording that was not closed cleanly has no
    /// frame count to name the lengths by.
    package var copyMenu: CopyMenu {
        CopyMenu(masterFrames: recording.summary?.frames, away: recording.away)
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

    /// The line under the title, as plain text: "36:41 → 37 s · 62 MB", recorded length,
    /// then how long the play button's copy plays, then the size.
    package var detail: String {
        if let status { return status }
        return "\(recordedLength) → \(playLength) · \(Format.size(recording.bytes))"
    }

    /// The same line, with the playing length in the accent colour.
    private var meta: Text {
        if let status { return Text(status) }
        return Text("\(recordedLength) \(Text("→ \(playLength)").foregroundStyle(.tint)) · \(Format.size(recording.bytes))")
    }

    package var metaHelp: String {
        guard status == nil, let summary = recording.summary else { return "" }
        guard case .share(let speed, _) = primary else {
            return "Recorded for \(Format.clock(summary.seconds)). The full-size copy plays in \(playLength)."
        }
        let skipped = recording.away?.skippedFrames ?? 0
        let away = skipped > 0 ? ", leaving out \(RecordingLibrary.lengthLabel(seconds: Double(skipped))) away" : ""
        return "Recorded for \(Format.clock(summary.seconds)). The \(speed.rawValue)× copy plays in \(playLength)\(away)."
    }

    /// Text that replaces the lengths: still recording, making a copy, or never closed.
    private var status: String? {
        if recording.isInProgress { return "Recording… · \(Format.size(recording.bytes))" }
        if let export, case .share = export.kind {
            return "Making a copy… \(Int(export.fraction * 100))%"
        }
        if recording.summary == nil { return "Not closed cleanly · \(Format.size(recording.bytes))" }
        return nil
    }

    private var recordedLength: String {
        Format.clock(recording.summary?.seconds ?? 0)
    }

    private var playLength: String {
        RecordingLibrary.lengthLabel(seconds: primary.seconds(masterFrames: recording.summary?.frames ?? 0, away: recording.away))
    }
}

/// A row's share or folder button: a small white square on a light window, grey on a dark one.
struct Chip: View {
    let systemName: String
    let isPressed: Bool

    var body: some View {
        Image(systemName: systemName)
            .font(.callout.weight(.medium))
            .foregroundStyle(.primary)
            .frame(width: 28, height: 26)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.chip))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Palette.chipEdge))
            .opacity(isPressed ? 0.7 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

struct ChipButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .foregroundStyle(.primary)
            .frame(width: 28, height: 26)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.chip))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Palette.chipEdge))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

/// The play button: a grey square that turns the accent colour while its row is under
/// the pointer.
struct PlayButtonStyle: ButtonStyle {
    let highlighted: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(highlighted ? Color.white : Color.primary)
            .frame(width: 28, height: 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(highlighted ? Color.accentColor : Palette.well))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}
