import AppKit
import OneHertzCore
import SwiftUI

extension Palette {
    /// Captions and section heads in the inspector (#a1a1a9 in the design).
    static let caption = adaptive(
        light: NSColor(srgbRed: 0.631, green: 0.631, blue: 0.663, alpha: 1), dark: NSColor(white: 1, alpha: 0.45))
    /// "Show in Finder to Delete…": the design's red (#ca3a31 text, #dc2626 icon).
    static let dangerText = adaptive(
        light: NSColor(srgbRed: 0.792, green: 0.227, blue: 0.192, alpha: 1),
        dark: NSColor(srgbRed: 1, green: 0.42, blue: 0.38, alpha: 1))
    static let dangerIcon = adaptive(
        light: NSColor(srgbRed: 0.863, green: 0.149, blue: 0.149, alpha: 1),
        dark: NSColor(srgbRed: 1, green: 0.42, blue: 0.38, alpha: 1))
}

/// The right column for the selected clip: the inline player, "Source Frames" and
/// "Estimated Output", the activity section (`HandsSection`), the 2x2 speed tiles, Export, and the file options. With no clip it
/// says to select one.
struct ClipInspector: View {
    /// Nil when nothing is selected.
    let clip: Clip?
    /// The made share copy to play, from the model; `.none` when there is none.
    let playback: ClipPlayback
    /// The one global share speed.
    let speed: ShareExporter.Speed
    let actions: MenuActions
    let now: Date
    let calendar: Calendar
    /// Why the last title or favorite change was not saved, shown under the title field.
    var notesFailure: String?
    /// How the window's Escape puts the title field's stored text back.
    var titleHandle: TitleFieldHandle?
    /// Reports whether the title field has the keyboard, for the window's Escape.
    var titleEditing: (Bool) -> Void = { _ in }

    static let titleCaption = "Title"
    static let markFavoriteTitle = "Mark as Favorite"
    static let favoriteTitle = "Favorite"
    static let favoriteHelp = "A favorite is kept in the Favorites list. Press again to remove it."
    static let emptyTitle = "No Clip Selected"
    static let emptyText = "Select a clip to see its details."
    static let selectedCaption = "Selected Clip"
    static let sourceFramesCaption = "Source Frames"
    static let estimatedOutputCaption = "Estimated Output"
    static let exportHeading = "Export Timelapse"
    static let exportFormat = "H.264 · MP4"
    static let fileOptionsHeading = "File Options"
    static let revealTitle = "Reveal in Finder"
    static let copyPathTitle = "Copy File Path"
    static let copiedTitle = "Copied"
    static let recordingNote = "Stop the recording to export it."

    var body: some View {
        Group {
            if let clip {
                Content(
                    clip: clip, playback: playback, speed: speed, actions: actions, now: now, calendar: calendar,
                    notesFailure: notesFailure, titleHandle: titleHandle, titleEditing: titleEditing)
                    .id(clip.recording.id)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "film").font(.paneFont(22, .light)).foregroundStyle(Palette.caption)
                    Text(Self.emptyTitle).font(.paneFont(13, .semibold))
                    Text(Self.emptyText).font(.paneFont(11)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.inspector)
    }

    /// "Export 120× MP4", "Exporting 60× 40%" (the kind being made), "Open 120× MP4".
    static func exportButtonTitle(
        speed: ShareExporter.Speed, export: (kind: RecordingLibrary.Copy.Kind, fraction: Double)?, isMade: Bool
    ) -> String {
        let title = WorkspaceText.exportTitle(speed: speed, export: export, isMade: isMade)
        return export != nil ? title : "\(title) MP4"
    }

    static func labels(
        clip: Clip?, playback: ClipPlayback, speed: ShareExporter.Speed, now: Date, calendar: Calendar, notesFailure: String? = nil,
        projects: [ProjectList.Project] = []
    ) -> [String] {
        guard let clip else { return ["empty: \(emptyTitle) / \(emptyText)"] }
        let kind = RecordingLibrary.Copy.Kind.share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight)
        let live = clip.recording.isInProgress
        var lines = [
            "caption: \(selectedCaption.uppercased()) / size \(clip.size)",
            "title: \(clip.headline)",
            "subtitle: \(WorkspaceText.subtitle(for: clip, now: now, calendar: calendar))",
        ]
        lines.append(
            "\(titleCaption) field: \"\(clip.recording.notes?.title ?? "")\" (placeholder: \(clip.automaticHeadline); saves on Return and when it loses focus; Escape puts the saved title back)"
                + (live ? " (disabled)" : ""))
        if let notesFailure { lines.append("warning: \(notesFailure)") }
        if !live {
            lines.append(clip.isFavorite ? "button: \(favoriteTitle) [on] (press to remove)" : "button: \(markFavoriteTitle)")
        }
        let shared = ProjectText.shared([clip.recording], in: projects)
        lines.append(
            "\(ProjectText.caption) menu: \(ProjectText.pickerTitle(shared, in: projects)) (choices: \(ProjectText.choicesLabel(shared, in: projects)))"
                + (live ? " (disabled)" : ""))
        lines += InspectorPlayer.labels(playback: playback, speed: speed, isMaking: clip.export != nil, canMake: !live)
        lines += [
            "\(sourceFramesCaption): \(WorkspaceText.sourceFrames(for: clip))",
            "\(estimatedOutputCaption): \(WorkspaceText.estimatedOutput(for: clip, speed: speed))",
        ]
        if !live { lines += HandsText.labels(clip.details.hands) }
        lines += [
            "\(exportHeading.uppercased()) / \(exportFormat)",
            "speed: " + ShareExporter.Speed.allCases.map { tile in
                let tileKind = RecordingLibrary.Copy.Kind.share(speed: tile, height: RecordingLibrary.Copy.Kind.standardHeight)
                let name = WorkspaceText.speedName(tile) + (clip.isMade(tileKind) ? " ✓" : "")
                return tile == speed ? "[\(name)]" : name
            }.joined(separator: " ") + " / \(WorkspaceText.speedText(speed))",
            "button: \(exportButtonTitle(speed: speed, export: clip.export, isMade: clip.isMade(kind)))"
                + (live || clip.export != nil ? " (disabled)" : ""),
        ]
        if live { lines.append("note: \(recordingNote)") }
        lines += [
            "\(fileOptionsHeading.uppercased()): \(revealTitle), \(copyPathTitle) (then \(copiedTitle)), \(WorkspaceText.showInFinderToDeleteTitle)"
                + (live ? " (disabled)" : ""),
            "help: \(WorkspaceText.showInFinderToDeleteHelp)",
        ]
        return lines
    }

    // MARK: Content

    private struct Content: View {
        let clip: Clip
        let playback: ClipPlayback
        let speed: ShareExporter.Speed
        let actions: MenuActions
        let now: Date
        let calendar: Calendar
        var notesFailure: String?
        var titleHandle: TitleFieldHandle?
        var titleEditing: (Bool) -> Void = { _ in }

        private var kind: RecordingLibrary.Copy.Kind {
            .share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight)
        }
        private var isLive: Bool { clip.recording.isInProgress }

        /// How long the playable copy runs, from the recording's frames and the copy's speed.
        private var copySeconds: Double? {
            guard !isLive, let frames = clip.recording.summary?.frames, let kind = playback.kind else { return nil }
            return kind.seconds(masterFrames: frames, away: clip.recording.away)
        }

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    ClipTitleField(
                        recording: clip.recording, placeholder: clip.automaticHeadline, failure: notesFailure,
                        actions: actions, handle: titleHandle, editing: titleEditing)
                        .padding(.top, 12)
                    if !isLive { favoriteButton.padding(.top, 8) }
                    ProjectPicker(targets: [clip.recording], actions: actions, isDisabled: isLive).padding(.top, 8)
                    InspectorPlayer(
                        picture: clip.details.picture, playback: playback, speed: speed, isMaking: clip.export != nil,
                        make: { actions.make(clip.recording, kind) }, copySeconds: copySeconds
                    )
                    .canMake(!isLive)
                    .live(clip.livePicture)
                    .padding(.top, 16)
                    infoTiles.padding(.top, 16)
                    if let hands = clip.details.hands, !isLive {
                        divided { HandsSection(hands: hands) }.padding(.top, 16)
                    }
                    divided { exportSection }.padding(.top, 16)
                    divided { fileOptions }.padding(.top, 16)
                }
                .padding(16)
            }
            .scrollBounceBehavior(.basedOnSize)
        }

        private func divided<V: View>(@ViewBuilder _ content: () -> V) -> some View {
            VStack(alignment: .leading, spacing: 0) {
                Rectangle().fill(Palette.line).frame(height: 1)
                content().padding(.top, 12)
            }
        }

        // Header

        private var header: some View {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(ClipInspector.selectedCaption.uppercased())
                        .font(.paneFont(10.5, .semibold)).tracking(0.525)
                        .foregroundStyle(Palette.caption)
                    Spacer(minLength: 8)
                    Text(clip.size)
                        .font(.paneMonoFont(10.5)).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Palette.well))
                }
                Text(clip.headline)
                    .font(.paneFont(13.5, .semibold)).lineLimit(1).truncationMode(.tail)
                    .padding(.top, 2)
                Text(WorkspaceText.subtitle(for: clip, now: now, calendar: calendar))
                    .font(.paneFont(11)).foregroundStyle(.secondary).lineLimit(2)
            }
            .accessibilityElement(children: .combine)
        }

        private var favoriteButton: some View {
            let on = clip.isFavorite
            return Button { actions.setFavorite([clip.recording], !on) } label: {
                HStack(spacing: 6) {
                    Image(systemName: on ? "star.fill" : "star")
                        .font(.paneFont(12))
                        .foregroundStyle(on ? Color.orange : Palette.caption)
                    Text(on ? ClipInspector.favoriteTitle : ClipInspector.markFavoriteTitle)
                }
            }
            .buttonStyle(.control(.standard, isOn: on))
            .help(ClipInspector.favoriteHelp)
            .accessibilityAddTraits(on ? .isSelected : [])
        }

        // Info tiles

        private var infoTiles: some View {
            HStack(spacing: 8) {
                tile(ClipInspector.sourceFramesCaption, WorkspaceText.sourceFrames(for: clip))
                tile(ClipInspector.estimatedOutputCaption, WorkspaceText.estimatedOutput(for: clip, speed: speed))
            }
        }

        private func tile(_ caption: String, _ value: String) -> some View {
            VStack(alignment: .leading, spacing: 2) {
                Text(caption).font(.paneFont(10)).foregroundStyle(Palette.caption)
                Text(value).font(.paneFont(11, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
            .accessibilityElement(children: .combine)
        }

        // Export

        private var exportSection: some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(ClipInspector.exportHeading.uppercased())
                        .font(.paneFont(11, .semibold)).tracking(0.55).foregroundStyle(Palette.caption)
                    Spacer(minLength: 8)
                    Text(ClipInspector.exportFormat).font(.paneFont(10.5)).foregroundStyle(Palette.caption)
                }
                SpeedSegments(
                    speed: speed, fills: true,
                    made: Set(ShareExporter.Speed.allCases.filter {
                        clip.isMade(.share(speed: $0, height: RecordingLibrary.Copy.Kind.standardHeight))
                    }),
                    set: actions.setPlaySpeed)
                    .padding(.top, 10)
                Text(WorkspaceText.speedText(speed))
                    .font(.paneFont(10.5)).foregroundStyle(Palette.caption).padding(.top, 6)
                exportButton.padding(.top, 10)
                if isLive {
                    Text(ClipInspector.recordingNote)
                        .font(.paneFont(10.5)).foregroundStyle(.secondary).padding(.top, 6)
                }
            }
        }

        private var exportButton: some View {
            let made = clip.isMade(kind)
            let busy = clip.export != nil
            let title = ClipInspector.exportButtonTitle(speed: speed, export: clip.export, isMade: made)
            return Button {
                if made { actions.play(clip.recording, kind) } else { actions.make(clip.recording, kind) }
            } label: {
                HStack(spacing: 6) {
                    if let export = clip.export {
                        ProgressView(value: export.fraction).progressViewStyle(.circular).controlSize(.small).tint(.white)
                    } else {
                        Image(systemName: made ? "play.fill" : "square.and.arrow.down").font(.paneFont(12, .medium))
                    }
                    Text(title).monospacedDigit()
                }
            }
            .buttonStyle(.control(.prominent, height: .large, fills: true))
            .disabled(busy || isLive)
        }

        // File options

        private var fileOptions: some View {
            VStack(alignment: .leading, spacing: 0) {
                Text(ClipInspector.fileOptionsHeading.uppercased())
                    .font(.paneFont(11, .semibold)).tracking(0.55).foregroundStyle(Palette.caption)
                VStack(spacing: 6) {
                    OptionRow(symbol: "folder", title: ClipInspector.revealTitle, iconColor: .accentColor, textColor: .primary.opacity(0.8)) {
                        actions.reveal(clip.recording)
                    }
                    CopyPathRow { actions.copyPath(clip.recording) }
                    OptionRow(
                        symbol: "folder.badge.minus", title: WorkspaceText.showInFinderToDeleteTitle,
                        iconColor: Palette.dangerIcon, textColor: Palette.dangerText,
                        help: WorkspaceText.showInFinderToDeleteHelp
                    ) { actions.showInFinderToDelete(clip.recording) }
                    .disabled(isLive)
                }
                .padding(.top, 10)
            }
        }
    }

    private struct OptionRow: View {
        let symbol: String
        let title: String
        let iconColor: Color
        let textColor: Color
        var help: String? = nil
        let action: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: action) {
                HStack(spacing: 8) {
                    Image(systemName: symbol).font(.paneFont(12)).foregroundStyle(iconColor).frame(width: 16)
                    Text(title).font(.paneFont(12, .medium)).foregroundStyle(textColor)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10).frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Palette.hover : .clear))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(help ?? title)
        }
    }

    /// "Copy File Path", which reads "Copied" for a moment after the click.
    private struct CopyPathRow: View {
        let copy: () -> Void
        @State private var copied = false
        @State private var reset: Task<Void, Never>?

        var body: some View {
            OptionRow(
                symbol: copied ? "checkmark" : "doc.on.doc", title: copied ? ClipInspector.copiedTitle : ClipInspector.copyPathTitle,
                iconColor: copied ? .accentColor : Palette.caption, textColor: .primary.opacity(0.8),
                help: "Copy the path of the recording to the pasteboard"
            ) {
                copy()
                copied = true
                reset?.cancel()
                reset = Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    if !Task.isCancelled { copied = false }
                }
            }
            .onDisappear { reset?.cancel() }
        }
    }
}

/// How the window's Escape reaches the title field: the field says what puts its stored
/// text back and lets go of the keyboard. A reference the panel keeps, so setting it costs
/// no pass.
@MainActor
final class TitleFieldHandle {
    var revert: () -> Void = {}
}

/// "Title" over a text field: the person's own title for the recording, with the automatic
/// line as its placeholder. The draft is this view's own state: typing runs no pass over the
/// library. It is saved (one new notes file) on Return and when the field loses the keyboard,
/// only when it differs from what is stored; an emptied field goes back to automatic. A
/// field that goes away (another clip selected) saves its draft to the recording it was
/// typed for. Escape puts the stored text back first (`TitleFieldHandle`).
struct ClipTitleField: View {
    let recording: Recording
    let placeholder: String
    var failure: String?
    let actions: MenuActions
    var handle: TitleFieldHandle?
    var editing: (Bool) -> Void = { _ in }

    @State private var draft: String
    @FocusState private var focused: Bool

    init(
        recording: Recording, placeholder: String, failure: String? = nil, actions: MenuActions,
        handle: TitleFieldHandle? = nil, editing: @escaping (Bool) -> Void = { _ in }
    ) {
        self.recording = recording
        self.placeholder = placeholder
        self.failure = failure
        self.actions = actions
        self.handle = handle
        self.editing = editing
        _draft = State(initialValue: recording.notes?.title ?? "")
    }

    private var stored: String { recording.notes?.title ?? "" }

    /// Saves the draft when it differs from what is stored.
    private func commit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text != stored else { return }
        actions.setTitle(recording, text.isEmpty ? nil : text)
    }

    var body: some View {
        // Every pass: Escape puts back what is stored now.
        let _ = handle?.revert = { draft = stored; focused = false }
        VStack(alignment: .leading, spacing: 4) {
            Text(ClipInspector.titleCaption)
                .font(.paneFont(10.5, .semibold)).foregroundStyle(Palette.caption)
            TextField(placeholder, text: $draft)
                .textFieldStyle(.plain)
                .font(.paneFont(12.5))
                .focused($focused)
                .disabled(recording.isInProgress)
                .onSubmit { commit() }
                .padding(.horizontal, 8).frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.card))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(focused ? Color.accentColor : Palette.line, lineWidth: 1))
            if let failure {
                Text(failure)
                    .font(.paneFont(10.5)).foregroundStyle(Palette.warningText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: focused) { _, now in
            editing(now)
            if !now { commit() }
        }
        .onDisappear {
            commit()
            editing(false)
        }
    }
}
