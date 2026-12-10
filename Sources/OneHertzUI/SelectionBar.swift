import AppKit
import OneHertzCore
import SwiftUI

/// The bar at the bottom while the inspector is hidden and a clip is selected: its picture,
/// title, the speed (the one global share speed), Export, "Inspect", and play, folder and
/// show-in-Finder-to-delete icons. The line above it is the panel's.
struct SelectionBar: View {
    let clip: Clip
    let speed: ShareExporter.Speed
    let actions: MenuActions
    /// Shows the inspector.
    let inspect: () -> Void

    static let inspectTitle = "Inspect"
    static let inspectHelp = "Show the inspector (⇧⌘B)"
    static let playHelp = "Play"

    private var kind: RecordingLibrary.Copy.Kind { .share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight) }
    private var isMade: Bool { clip.isMade(kind) }

    /// What the bar shows at a width. Each step down drops or shrinks one thing and nothing
    /// else changes: the controls keep their size and 8 pt between them, and only the
    /// title column is cut with an ellipsis. `ordered` runs widest first; `ViewThatFits` takes the first
    /// that fits.
    struct Arrangement: Equatable {
        var showsMetadata = true
        var speedIsMenu = false
        var inspectIsIcon = false
        var exportIsIcon = false

        static let ordered: [Arrangement] = [
            Arrangement(),
            Arrangement(showsMetadata: false),
            Arrangement(showsMetadata: false, speedIsMenu: true),
            Arrangement(showsMetadata: false, speedIsMenu: true, inspectIsIcon: true),
            Arrangement(showsMetadata: false, speedIsMenu: true, inspectIsIcon: true, exportIsIcon: true),
        ]
        static var narrowest: Arrangement { ordered[ordered.count - 1] }
    }

    /// The gap between the bar's controls, and the least of the title column when it has
    /// metadata and when it has not.
    static let gap: CGFloat = 8
    static let titleIdealWithMetadata: CGFloat = 170
    static let titleIdeal: CGFloat = 96

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Arrangement.ordered.indices, id: \.self) { row(Arrangement.ordered[$0]) }
        }
        // The whole height the panel gives it: a surface only as tall as its controls
        // floated as a band with the canvas above and below.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .raisedBar()
        .accessibilityElement(children: .contain)
    }

    func row(_ arrangement: Arrangement) -> some View {
        HStack(spacing: Self.gap) {
            thumbnail
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(clip.headline)
                        .font(.paneFont(12, .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let length = clip.recordedLength {
                        Text(length)
                            .font(.paneFont(10, .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Palette.well))
                            .fixedSize()
                    }
                }
                if arrangement.showsMetadata {
                    Text(Self.metadata(for: clip))
                        .font(.paneFont(10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(idealWidth: arrangement.showsMetadata ? Self.titleIdealWithMetadata : Self.titleIdeal, maxWidth: 320, alignment: .leading)
            Spacer(minLength: 0)
            BarSpeedControl(speed: speed, set: actions.setPlaySpeed, menu: arrangement.speedIsMenu)
            exportButton(icon: arrangement.exportIsIcon)
            BarInspectButton(icon: arrangement.inspectIsIcon, action: inspect)
            HStack(spacing: 4) {
                iconButton("play", help: Self.playHelp, disabled: !clip.canPlay) { actions.play(clip.recording, clip.primary) }
                iconButton("folder", help: Clip.revealHelp, disabled: false) { actions.reveal(clip.recording) }
                iconButton(
                    "folder.badge.minus", help: WorkspaceText.showInFinderToDeleteHelp, disabled: clip.recording.isInProgress,
                    label: WorkspaceText.showInFinderToDeleteTitle
                ) { actions.showInFinderToDelete(clip.recording) }
            }
            .fixedSize()
        }
        .padding(.horizontal, 16)
    }

    private var thumbnail: some View {
        ClipPicture(image: clip.details.picture, live: clip.livePicture)
            .frame(width: 44, height: 28)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.edge))
            .environment(\.colorScheme, .dark)
            .accessibilityHidden(true)
    }

    private func exportButton(icon: Bool) -> some View {
        let title = WorkspaceText.exportTitle(speed: speed, export: clip.export, isMade: isMade)
        return Button {
            // A copy that exists is opened; the model makes one only when there is none.
            if isMade { actions.play(clip.recording, kind) } else { actions.make(clip.recording, kind) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isMade ? "checkmark" : "arrow.down.to.line").font(.paneFont(11, .semibold))
                if !icon {
                    Text(title)
                        .font(.paneFont(11.5, .medium).monospacedDigit())
                        .lineLimit(1)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, icon ? 0 : 10)
            .frame(width: icon ? 30 : nil, height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.accentColor))
            .opacity(isDisabled ? 0.5 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .fixedSize()
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(clip.help(for: kind))
        .accessibilityLabel(title)
    }

    private var isDisabled: Bool { clip.export != nil || clip.recording.isInProgress }

    private func iconButton(_ symbol: String, help: String, disabled: Bool, label: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.paneFont(12, .medium))
                .foregroundStyle(.primary)
                // 26, not 28: the narrowest step fits the 440 pt column with points to spare
                // (at 28 it was one point over on the CI machine, whose text runs wider).
                .frame(width: 26, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.chip))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.raisedBarEdge))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .help(help)
        .accessibilityLabel(label ?? help)
    }

    /// "Today 1:40 PM · 5.1 MB · Not yet exported", or which copies exist.
    static func metadata(for clip: Clip, now: Date = Date(), calendar: Calendar = .current) -> String {
        var parts: [String] = []
        if let created = clip.recording.created {
            let day = Format.dayTitle(calendar.startOfDay(for: created), now: now, calendar: calendar)
            parts.append("\(day) \(Format.time(created))")
        } else {
            parts.append(clip.recording.name)
        }
        parts.append(clip.size)
        if clip.recording.isInProgress {
            parts.append("Recording now")
        } else if let state = clip.state {
            parts.append(state)
        } else if clip.made.isEmpty {
            parts.append("Not yet exported")
        } else {
            parts.append("Made \(clip.made.joined(separator: " "))")
        }
        return parts.joined(separator: " · ")
    }

    static func labels(clip: Clip, speed: ShareExporter.Speed, now: Date = Date(), calendar: Calendar = .current) -> [String] {
        let kind = RecordingLibrary.Copy.Kind.share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight)
        let isMade = clip.isMade(kind)
        let disabled = clip.export != nil || clip.recording.isInProgress
        return [
            "clip: \(clip.headline)\(clip.recordedLength.map { " [\($0)]" } ?? "")",
            "  \(metadata(for: clip, now: now, calendar: calendar))",
            "speed: " + ShareExporter.Speed.allCases.map { $0 == speed ? "[\(WorkspaceText.speedName($0))]" : WorkspaceText.speedName($0) }.joined(separator: " "),
            "button: \(WorkspaceText.exportTitle(speed: speed, export: clip.export, isMade: isMade))\(disabled ? " (disabled)" : "") (help: \(clip.help(for: kind)))",
            "button: \(inspectTitle)",
            "icons: \(playHelp)\(clip.canPlay ? "" : " (disabled)"), \(Clip.revealHelp), \(WorkspaceText.showInFinderToDeleteTitle) (help: \(WorkspaceText.showInFinderToDeleteHelp))",
        ]
    }
}

/// The bar's speed control: the segments, or one menu where they do not fit. It sets the one
/// global share speed, for one clip and for several.
struct BarSpeedControl: View {
    let speed: ShareExporter.Speed
    let set: @MainActor (ShareExporter.Speed) -> Void
    let menu: Bool

    private var speedBinding: Binding<ShareExporter.Speed> { Binding(get: { speed }, set: { set($0) }) }

    @ViewBuilder var body: some View {
        if menu {
            Menu {
                Picker(MenuSettings.speedTitle, selection: speedBinding) {
                    ForEach(ShareExporter.Speed.allCases, id: \.self) { Text(WorkspaceText.speedName($0)).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: 4) {
                    Text(WorkspaceText.speedName(speed)).font(.paneFont(11.5, .medium).monospacedDigit())
                    Image(systemName: "chevron.up.chevron.down").font(.paneFont(9, .semibold))
                }
                .foregroundStyle(.primary.opacity(0.8))
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.well))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(MenuSettings.speedTitle)
            .accessibilityLabel(MenuSettings.speedTitle)
        } else {
            Picker(MenuSettings.speedTitle, selection: speedBinding) {
                ForEach(ShareExporter.Speed.allCases, id: \.self) { Text(WorkspaceText.speedName($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            // Its own width, never a fixed one: the segments draw past a frame that is too
            // narrow for them and run under the button beside it.
            .fixedSize()
            .help(MenuSettings.speedTitle)
        }
    }
}

/// "Inspect": shows the inspector. An icon where the word does not fit.
struct BarInspectButton: View {
    let icon: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if !icon { Text(SelectionBar.inspectTitle) }
                Image(systemName: icon ? "sidebar.right" : "chevron.right").font(.paneFont(icon ? 12 : 9, .semibold))
            }
            .font(.paneFont(11.5, .medium))
            .lineLimit(1)
            .foregroundStyle(.primary.opacity(0.8))
            .padding(.horizontal, icon ? 0 : 10)
            .frame(width: icon ? 30 : nil, height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.well))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .fixedSize()
        }
        .buttonStyle(.plain)
        .help(SelectionBar.inspectHelp)
        .accessibilityLabel(SelectionBar.inspectTitle)
    }
}

extension View {
    /// The selection bar's surface: its own fill, a visible top edge and a soft shadow up
    /// onto the clips, in light and dark.
    func raisedBar() -> some View {
        background(Palette.raisedBar.shadow(.drop(color: .black.opacity(0.16), radius: 7, y: -2)))
            .overlay(alignment: .top) { Rectangle().fill(Palette.raisedBarEdge).frame(height: 1) }
    }
}
