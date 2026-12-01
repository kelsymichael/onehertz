import AppKit
import OneHertzCore
import SwiftUI

/// What a clip shows beyond the recording itself: its picture and what was on screen.
package struct ClipDetails {
    /// A frame of the master, or the live preview for the recording in progress.
    package var picture: CGImage?
    /// "Figma · Menubar UI": the app and window used most. Nil until read, or when the
    /// recording has no context log.
    package var context: String?

    package init(picture: CGImage? = nil, context: String? = nil) {
        self.picture = picture
        self.context = context
    }
}

/// One recording, as text: its title, lengths, help and share menu. Both the card and the
/// list row read it, and so does a tool that checks the words without a screen.
package struct Clip {
    package let recording: Recording
    package let details: ClipDetails
    /// The copy being made of this recording and how far it has got (0 to 1), if any.
    package let export: (kind: RecordingLibrary.Copy.Kind, fraction: Double)?
    /// The copy the play button opens: a share copy at the chosen speed.
    package let primary: RecordingLibrary.Copy.Kind

    package init(
        recording: Recording, details: ClipDetails = ClipDetails(),
        export: (kind: RecordingLibrary.Copy.Kind, fraction: Double)? = nil, primary: RecordingLibrary.Copy.Kind = .standard
    ) {
        self.recording = recording
        self.details = details
        self.export = export
        self.primary = primary
    }

    package static let shareHelp = "Share: other speeds, and full-size copies"
    package static let revealHelp = "Show in Finder"
    package static let playTitle = "Play"

    package var title: String {
        recording.created.map(Format.day) ?? recording.name
    }

    /// How long the play button's copy plays: "37 s". Nil while recording or for a
    /// recording that was not closed cleanly.
    package var playLength: String? {
        guard !recording.isInProgress, let frames = recording.summary?.frames else { return nil }
        return RecordingLibrary.lengthLabel(seconds: primary.seconds(masterFrames: frames, away: recording.away))
    }

    package var size: String { Format.size(recording.bytes) }

    /// The line under the title: what was on screen, or what the clip is doing.
    package var subtitle: String {
        if recording.isInProgress { return "Recording now" }
        if let export, case .share = export.kind { return "Making a copy… \(Int(export.fraction * 100))%" }
        if let context = details.context { return context }
        if recording.summary == nil { return "Not closed cleanly" }
        return "Recorded \(Format.clock(recording.summary?.seconds ?? 0))"
    }

    /// The menu behind the share button. A recording that was not closed cleanly has no
    /// frame count to name the lengths by.
    package var copyMenu: CopyMenu {
        CopyMenu(masterFrames: recording.summary?.frames, away: recording.away)
    }

    package var canPlay: Bool { !recording.isInProgress && export == nil }

    package func help(for kind: RecordingLibrary.Copy.Kind) -> String {
        let made = recording.playable.contains(kind)
        switch kind {
        case .share(let speed, let height):
            return made ? "Play the \(height)p copy at \(speed.rawValue)×" : "Make a small \(height)p copy at \(speed.rawValue)× and play it"
        case .original(let rate):
            return made ? "Play the full-size \(rate) fps copy" : "Make a full-size \(rate) fps copy and play it"
        }
    }

    /// The tooltip on the clip: recorded length, copy length, time away left out.
    package var lengthHelp: String {
        if recording.isInProgress { return "Still recording · \(size)" }
        guard let summary = recording.summary, let playLength else { return "Not closed cleanly, so it has no length yet · \(size)" }
        guard case .share(let speed, _) = primary else {
            return "Recorded for \(Format.clock(summary.seconds)). The full-size copy plays in \(playLength)."
        }
        let skipped = recording.away?.skippedFrames ?? 0
        let away = skipped > 0 ? ", leaving out \(RecordingLibrary.lengthLabel(seconds: Double(skipped))) away" : ""
        return "Recorded for \(Format.clock(summary.seconds)). The \(speed.rawValue)× copy plays in \(playLength)\(away)."
    }

    /// The clip as a person reads it, its menus included.
    package var labels: [String] {
        var lines = ["clip: \(title)", "  \(playLength.map { "\($0) video · " } ?? "")\(size) · \(subtitle)"]
        lines.append("  help: \(lengthHelp)")
        if recording.isInProgress {
            lines.append("  picture: live preview; on hover: folder (help: \(Self.revealHelp))")
            return lines
        }
        lines.append("  click: \(export == nil ? "play" : "making a copy"); help: \(help(for: primary))")
        lines.append("  on hover: share menu (help: \(Self.shareHelp)), folder (help: \(Self.revealHelp))")
        for section in copyMenu.sections {
            lines.append("    \(section.title)")
            for item in section.items {
                lines.append("      \(item.title)  (help: \(help(for: item.kind)))")
            }
        }
        lines.append("  right-click: \(Self.playTitle), the share items, \(Self.revealHelp)")
        return lines
    }
}

/// What a clip's buttons do.
struct ClipActions {
    let play: @MainActor (RecordingLibrary.Copy.Kind) -> Void
    let reveal: @MainActor () -> Void
    let appear: @MainActor () -> Void
}

/// A clip in the grid: its picture with the copy's length and the size, the day it was
/// recorded and what was on screen. Click to play; under the pointer, share and folder.
struct ClipCard: View {
    let clip: Clip
    let actions: ClipActions
    @State private var isHovering: Bool

    init(clip: Clip, actions: ClipActions, hovering: Bool = false) {
        self.clip = clip
        self.actions = actions
        _isHovering = State(initialValue: hovering)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            picture
            VStack(alignment: .leading, spacing: 1) {
                Text(clip.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                Text(clip.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.card))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isHovering && clip.canPlay ? Palette.length.opacity(0.7) : Palette.edge))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { isHovering = $0 }
        .onTapGesture { if clip.canPlay { actions.play(clip.primary) } }
        .onAppear { actions.appear() }
        .contextMenu { ClipMenus.context(clip, actions) }
        .help(clip.lengthHelp)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(clip.title), \(clip.subtitle)")
        .accessibilityAction(named: Clip.playTitle) { if clip.canPlay { actions.play(clip.primary) } }
        .accessibilityAction(named: Clip.revealHelp) { actions.reveal() }
    }

    private var picture: some View {
        ZStack {
            ClipPicture(image: clip.details.picture)
            // The dimming and the play mark sit under the badges and buttons and take no
            // clicks, so Share and Show in Finder stay clickable, a copy in progress included.
            Group {
                if let export = clip.export {
                    Color.black.opacity(0.45)
                    ProgressView(value: export.fraction)
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                        .tint(.white)
                        .accessibilityLabel("Making a copy")
                } else if isHovering, clip.canPlay {
                    Color.black.opacity(0.3)
                    Image(systemName: "play.fill")
                        .font(.callout.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(.white))
                        .shadow(color: .black.opacity(0.3), radius: 3)
                }
            }
            .allowsHitTesting(false)
            VStack {
                HStack(alignment: .top) {
                    if clip.recording.isInProgress {
                        Pill {
                            HStack(spacing: 4) {
                                Circle().fill(.red).frame(width: 6, height: 6)
                                Text("Live")
                            }
                        }
                    } else if let length = clip.playLength {
                        Pill { Text(length).foregroundStyle(Palette.lengthOnPicture) }
                    }
                    Spacer()
                    Pill { Text(clip.size).foregroundStyle(.white.opacity(0.85)) }
                }
                .allowsHitTesting(false)
                Spacer()
                if isHovering {
                    HStack {
                        Spacer()
                        ClipMenus.buttons(clip, actions)
                    }
                }
            }
            .padding(6)
        }
        .frame(height: ClipCard.pictureHeight)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    static let pictureHeight: CGFloat = 86
}

/// A clip in the list: a small picture, the day and what was on screen with the size, and
/// the copy's length; under the pointer the length gives way to share and folder.
struct ClipRow: View {
    let clip: Clip
    let actions: ClipActions
    @State private var isHovering: Bool

    static let height: CGFloat = 48

    init(clip: Clip, actions: ClipActions, hovering: Bool = false) {
        self.clip = clip
        self.actions = actions
        _isHovering = State(initialValue: hovering)
    }

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                ClipPicture(image: clip.details.picture)
                if let export = clip.export {
                    Color.black.opacity(0.45)
                    ProgressView(value: export.fraction)
                        .progressViewStyle(.circular)
                        .controlSize(.mini)
                        .tint(.white)
                } else if clip.recording.isInProgress {
                    Circle().fill(.red).frame(width: 8, height: 8)
                } else if isHovering {
                    Color.black.opacity(0.35)
                    Image(systemName: "play.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 56, height: 34)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.edge))
            .environment(\.colorScheme, .dark)
            VStack(alignment: .leading, spacing: 1) {
                Text(clip.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                Text("\(clip.subtitle) · \(clip.size)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            ZStack(alignment: .trailing) {
                if let length = clip.playLength {
                    Text(length)
                        .font(.subheadline.weight(.medium).monospaced())
                        .foregroundStyle(Palette.length)
                        .opacity(isHovering ? 0 : 1)
                }
                ClipMenus.buttons(clip, actions)
                    .opacity(isHovering ? 1 : 0)
                    .allowsHitTesting(isHovering)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: Self.height)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isHovering ? Palette.hover : Color.clear))
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onHover { isHovering = $0 }
        .onTapGesture { if clip.canPlay { actions.play(clip.primary) } }
        .onAppear { actions.appear() }
        .contextMenu { ClipMenus.context(clip, actions) }
        .help(clip.lengthHelp)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(clip.title), \(clip.subtitle)")
        .accessibilityAction(named: Clip.playTitle) { if clip.canPlay { actions.play(clip.primary) } }
        .accessibilityAction(named: Clip.revealHelp) { actions.reveal() }
    }
}

/// A recording's picture, or a dark blank while it loads.
struct ClipPicture: View {
    let image: CGImage?

    var body: some View {
        ZStack {
            Rectangle().fill(Palette.blank)
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            }
        }
    }
}

/// The share menu, the folder button and the right-click menu, shared by card and row.
@MainActor
enum ClipMenus {
    @ViewBuilder
    static func buttons(_ clip: Clip, _ actions: ClipActions) -> some View {
        HStack(spacing: 5) {
            if !clip.recording.isInProgress {
                // A plain-style menu draws its label as it is, so it can look like the button beside it.
                Menu {
                    items(clip, actions)
                } label: {
                    Chip(systemName: "square.and.arrow.up")
                        .accessibilityLabel("Share")
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(Clip.shareHelp)
            }
            Button {
                actions.reveal()
            } label: {
                Chip(systemName: "folder")
                    .accessibilityLabel(Clip.revealHelp)
            }
            .buttonStyle(.plain)
            .help(Clip.revealHelp)
        }
    }

    @ViewBuilder
    static func items(_ clip: Clip, _ actions: ClipActions) -> some View {
        ForEach(clip.copyMenu.sections, id: \.title) { section in
            Section(section.title) {
                ForEach(section.items, id: \.title) { item in
                    Button(item.title) { actions.play(item.kind) }
                        .help(clip.help(for: item.kind))
                }
            }
        }
    }

    @ViewBuilder
    static func context(_ clip: Clip, _ actions: ClipActions) -> some View {
        if !clip.recording.isInProgress {
            Button(Clip.playTitle) { actions.play(clip.primary) }
                .disabled(clip.export != nil)
            items(clip, actions)
            Divider()
        }
        Button(Clip.revealHelp) { actions.reveal() }
    }
}

/// A clip's share or folder button: a small white square on a light window, grey on a dark one.
struct Chip: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(width: 24, height: 22)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.chip))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.chipEdge))
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
