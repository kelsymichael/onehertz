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
                Content(clip: clip, playback: playback, speed: speed, actions: actions, now: now, calendar: calendar)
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

    static func labels(clip: Clip?, playback: ClipPlayback, speed: ShareExporter.Speed, now: Date, calendar: Calendar) -> [String] {
        guard let clip else { return ["empty: \(emptyTitle) / \(emptyText)"] }
        let kind = RecordingLibrary.Copy.Kind.share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight)
        let live = clip.recording.isInProgress
        var lines = [
            "caption: \(selectedCaption.uppercased()) / size \(clip.size)",
            "title: \(clip.headline)",
            "subtitle: \(WorkspaceText.subtitle(for: clip, now: now, calendar: calendar))",
        ]
        lines += InspectorPlayer.labels(playback: playback, speed: speed, isMaking: clip.export != nil, canMake: !live)
        lines += [
            "\(sourceFramesCaption): \(WorkspaceText.sourceFrames(for: clip))",
            "\(estimatedOutputCaption): \(WorkspaceText.estimatedOutput(for: clip, speed: speed))",
        ]
        if !live { lines += HandsText.labels(clip.details.hands) }
        lines += [
            "\(exportHeading.uppercased()) / \(exportFormat)",
            "speed tiles: " + ShareExporter.Speed.allCases.map { tile in
                let tileKind = RecordingLibrary.Copy.Kind.share(speed: tile, height: RecordingLibrary.Copy.Kind.standardHeight)
                let name = WorkspaceText.speedName(tile) + (clip.isMade(tileKind) ? " ✓" : "")
                let text = "\(name) \(WorkspaceText.speedText(tile))"
                return tile == speed ? "[\(text)]" : text
            }.joined(separator: ", "),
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
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
                    ForEach(ShareExporter.Speed.allCases, id: \.self) { speedTile($0) }
                }
                .padding(.top, 10)
                exportButton.padding(.top, 10)
                if isLive {
                    Text(ClipInspector.recordingNote)
                        .font(.paneFont(10.5)).foregroundStyle(.secondary).padding(.top, 6)
                }
            }
        }

        private func speedTile(_ tile: ShareExporter.Speed) -> some View {
            let selected = tile == speed
            let made = clip.isMade(.share(speed: tile, height: RecordingLibrary.Copy.Kind.standardHeight))
            return Button { actions.setPlaySpeed(tile) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(WorkspaceText.speedName(tile))
                        .font(.paneFont(12, .semibold))
                        .foregroundStyle(selected ? Color.accentColor : Color.primary)
                    Text(WorkspaceText.speedText(tile)).font(.paneFont(10)).foregroundStyle(Palette.caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .frame(height: 53)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? Color.accentColor.opacity(0.1) : Palette.card))
                .overlay(alignment: .topTrailing) {
                    if made {
                        Image(systemName: "checkmark").font(.paneFont(9, .bold))
                            .foregroundStyle(selected ? Color.accentColor : Color.secondary).padding(8)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(selected ? Color.accentColor : Palette.line, lineWidth: 1))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous).inset(by: -1)
                        .strokeBorder(Color.accentColor.opacity(selected ? 0.3 : 0), lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(WorkspaceText.speedName(tile)), \(WorkspaceText.speedText(tile))" + (made ? ", copy made" : ""))
            .accessibilityAddTraits(selected ? .isSelected : [])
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
                    Text(title).font(.paneFont(12.5, .medium)).monospacedDigit()
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(height: 35)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.accentColor))
                .opacity(busy || isLive ? 0.55 : 1)
                .shadow(color: .black.opacity(0.05), radius: 0.5, y: 1)
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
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
