import AppKit
import OneHertzCore
import SwiftUI

/// The words and menus a clip has in the workspace's centre column, shared by the grid
/// card, the list row and the pane's labels.
@MainActor
enum WorkspaceClipText {
    static let copyPathTitle = "Copy File Path"

    /// The ring around a selected clip, and its border.
    static let ringOpacity = 0.25

    /// "16 clips · 2.32 GB", under the "CLIPS" heading: every clip in the sections handed
    /// to the pane (a folded clip still counts), and their size. Nil when there are none.
    static func summary(_ sections: [ClipSection]) -> String? {
        let clips = sections.flatMap(\.clips)
        guard !clips.isEmpty else { return nil }
        let count = clips.count == 1 ? "1 clip" : "\(clips.count) clips"
        return "\(count) · \(Format.size(clips.reduce(0) { $0 + $1.recording.bytes }))"
    }

    /// The warnings a clip carries ("not closed", "cut short").
    static func warnings(_ clip: Clip) -> [Clip.Tag] { clip.tags.filter { $0.kind == .warning } }

    /// "✓ 60× 120×": the copies that exist. Nil when there are none.
    static func madeLine(_ clip: Clip) -> String? {
        clip.made.isEmpty ? nil : "✓ \(clip.made.joined(separator: " "))"
    }

    /// The card's one line as a person reads it: "1:42 PM · not closed · ✓ 60× 120×".
    static func infoLabel(_ clip: Clip) -> String {
        ([clip.detail(grouped: true)] + warnings(clip).map(\.text) + [madeLine(clip)].compactMap { $0 }).joined(separator: " · ")
    }

    /// The right-click menu: the existing items, then the path and the folder to delete in.
    @ViewBuilder
    static func menu(_ clip: Clip, _ actions: MenuActions) -> some View {
        ClipMenus.context(clip, clipActions(clip, actions))
        Divider()
        Button(copyPathTitle) { actions.copyPath(clip.recording) }
        Button(WorkspaceText.showInFinderToDeleteTitle) { actions.showInFinderToDelete(clip.recording) }
            .disabled(clip.recording.isInProgress)
            .help(WorkspaceText.showInFinderToDeleteHelp)
    }

    static func clipActions(_ clip: Clip, _ actions: MenuActions) -> ClipActions {
        let recording = clip.recording
        return ClipActions(
            play: { actions.play(recording, $0) }, reveal: { actions.reveal(recording) }, appear: { actions.appear(recording) })
    }

    /// What the menu offers, for the labels.
    static func menuLabel(_ clip: Clip) -> String {
        let existing = clip.recording.isInProgress ? Clip.revealHelp : "\(Clip.playTitle), the share items, \(Clip.revealHelp)"
        return "right-click: \(existing), \(copyPathTitle), \(WorkspaceText.showInFinderToDeleteTitle)"
    }
}

/// A clip in the grid: a 16:10 picture with how long it ran, what was on screen, and one line
/// of when, warnings and copies. Selected, it has the accent border and a ring.
struct WorkspaceClipCard: View {
    let clip: Clip
    let isSelected: Bool
    /// Drawn hovered whatever the pointer does (a tool's snapshot); the pointer is `pointerIsOver`.
    var isHovered = false
    let actions: MenuActions
    let select: () -> Void
    /// The share copy the model would play for this clip, and the one-at-a-time state, and
    /// what makes a copy: the picture's round button plays it in place.
    var playback: ClipPlayback = .none
    var speed: ShareExporter.Speed = .x60
    var focus: PlaybackFocus?
    var make: () -> Void = {}

    static let radius: CGFloat = 12

    /// The pointer is over this card: its own state, so only this card redraws for it.
    @State private var pointerIsOver = false
    private var hovering: Bool { isHovered || pointerIsOver }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Self.radius, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            picture
            VStack(alignment: .leading, spacing: 2) {
                Text(clip.headline)
                    .font(.paneFont(12, .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                // The time is never squeezed: a narrow card drops the copies, then the warning.
                ViewThatFits(in: .horizontal) {
                    infoLine(warnings: true, made: true)
                    infoLine(warnings: true, made: false)
                    infoLine(warnings: false, made: false)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(shape.fill(Palette.card))
        .clipShape(shape)
        .overlay(shape.strokeBorder(isSelected ? Palette.selection : Palette.edge, lineWidth: 1))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: Self.radius + 1, style: .continuous)
                    .stroke(Palette.selection.opacity(WorkspaceClipText.ringOpacity), lineWidth: 2)
                    .padding(-1)
            }
        }
        .contentShape(shape)
        .onHover { pointerIsOver = $0 }
        .onTapGesture(count: 2) {
            select()
            // Two quick presses of the round button are play and pause, not a double-click.
            if focus?.buttonWasJustPressed() == true { return }
            if clip.canPlay { actions.play(clip.recording, clip.primary) }
        }
        .simultaneousGesture(TapGesture().onEnded { select() })
        .onAppear { actions.appear(clip.recording) }
        .onDisappear { actions.disappear(clip.recording) }
        .contextMenu { WorkspaceClipText.menu(clip, actions) }
        .help(clip.lengthHelp)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(clip.headline), \(clip.title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction(named: Clip.playTitle) { if clip.canPlay { actions.play(clip.recording, clip.primary) } }
        .accessibilityAction(named: Clip.revealHelp) { actions.reveal(clip.recording) }
    }

    private func infoLine(warnings: Bool, made: Bool) -> some View {
        HStack(spacing: 0) {
            Text(clip.detail(grouped: true))
                .foregroundStyle(.secondary)
            if warnings {
                ForEach(WorkspaceClipText.warnings(clip), id: \.text) { tag in
                    Text(" · ").foregroundStyle(.secondary)
                    Text(tag.text).foregroundStyle(Palette.warningText).help(tag.help)
                }
            }
            if made, let line = WorkspaceClipText.madeLine(clip) {
                Text(" · ").foregroundStyle(.secondary)
                Text(line).foregroundStyle(Palette.length)
            }
        }
        .font(.paneFont(10.5).monospacedDigit())
        .lineLimit(1)
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var picture: some View {
        // The frame comes first and everything is laid over it, so a picture that fills
        // cannot push the badges past the edges.
        Color.clear
            .aspectRatio(1.6, contentMode: .fit)
            .overlay { ClipPicture(image: clip.details.picture, live: clip.livePicture) }
            .clipped()
            .overlay {
                ZStack {
                    if let export = clip.export {
                        Color.black.opacity(0.45)
                        VStack(spacing: 4) {
                            ProgressView(value: export.fraction)
                                .progressViewStyle(.circular)
                                .controlSize(.small)
                                .tint(.white)
                            Text("\(Int((export.fraction * 100).rounded()))%")
                                .font(.paneFont(10, .semibold).monospacedDigit())
                                .foregroundStyle(.white)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Making a copy")
                        .allowsHitTesting(false)
                    } else {
                        CardPlayOverlay(
                            clip: clip, isHovered: hovering, isSelected: isSelected, playback: playback, speed: speed,
                            focus: focus, select: select, make: make)
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                if clip.recording.isInProgress {
                    Pill {
                        HStack(spacing: 4) {
                            Circle().fill(.red).frame(width: 6, height: 6)
                            Text("Live")
                        }
                    }
                    .padding(8)
                    .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let length = clip.recordedLength {
                    Text(length)
                        .font(.paneFont(10, .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.black.opacity(0.75)))
                        .padding(8)
                        .allowsHitTesting(false)
                }
            }
            .environment(\.colorScheme, .dark)
    }
}

/// A clip in the list: the existing row's look, with a fill and a ring when selected.
struct WorkspaceClipRow: View {
    let clip: Clip
    let isSelected: Bool
    /// Drawn hovered whatever the pointer does (a tool's snapshot).
    var isHovered = false
    let actions: MenuActions
    let select: () -> Void

    static let height: CGFloat = 48

    @State private var pointerIsOver = false
    private var hovering: Bool { isHovered || pointerIsOver }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 9, style: .continuous) }

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                ClipPicture(image: clip.details.picture, live: clip.livePicture)
                if let export = clip.export {
                    Color.black.opacity(0.45)
                    ProgressView(value: export.fraction)
                        .progressViewStyle(.circular)
                        .controlSize(.mini)
                        .tint(.white)
                } else if clip.recording.isInProgress {
                    Circle().fill(.red).frame(width: 8, height: 8)
                } else if hovering {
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
                Text(clip.headline)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text("\(clip.detail(grouped: true)) · \(clip.size)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    ClipTags(tags: clip.tags)
                }
            }
            Spacer(minLength: 6)
            ZStack(alignment: .trailing) {
                if let length = clip.recordedLength {
                    Text(length)
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .opacity(hovering ? 0 : 1)
                }
                ClipMenus.buttons(clip, WorkspaceClipText.clipActions(clip, actions))
                    .opacity(hovering ? 1 : 0)
                    .allowsHitTesting(hovering)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: Self.height)
        .background(shape.fill(isSelected ? Palette.selectionFill : (hovering ? Palette.hover : Color.clear)))
        .overlay {
            if isSelected { shape.strokeBorder(Palette.selection, lineWidth: 1) }
        }
        .contentShape(shape)
        .onHover { pointerIsOver = $0 }
        .onTapGesture(count: 2) {
            select()
            if clip.canPlay { actions.play(clip.recording, clip.primary) }
        }
        .simultaneousGesture(TapGesture().onEnded { select() })
        .onAppear { actions.appear(clip.recording) }
        .onDisappear { actions.disappear(clip.recording) }
        .contextMenu { WorkspaceClipText.menu(clip, actions) }
        .help(clip.lengthHelp)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(clip.headline), \(clip.title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction(named: Clip.playTitle) { if clip.canPlay { actions.play(clip.recording, clip.primary) } }
        .accessibilityAction(named: Clip.revealHelp) { actions.reveal(clip.recording) }
    }
}


