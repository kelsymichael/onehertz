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
    /// The display that was recorded ("Built-in Display"), read from `session.json`. Nil
    /// until read, and for recordings made before the name was kept. On this Mac only: it
    /// can name a person's own device, so nothing shared carries it.
    package var displayName: String?
    /// The apps the recording used (`SessionContext.usedApps`): names only, never a window
    /// title. Empty until read. A search and the overview's app rows match them.
    package var apps: [String]
    /// How much of the recording had hands on, hands off and away (`Hands`): an estimate
    /// from the log. Nil until read, and for a recording whose log has no measure of change.
    package var hands: Hands?

    package init(
        picture: CGImage? = nil, context: String? = nil, displayName: String? = nil, apps: [String] = [], hands: Hands? = nil
    ) {
        self.picture = picture
        self.context = context
        self.displayName = displayName
        self.apps = apps
        self.hands = hands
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
    /// The live preview of a recording in progress, read by its picture alone.
    let livePicture: (@MainActor () -> CGImage?)?

    package init(
        recording: Recording, details: ClipDetails = ClipDetails(),
        export: (kind: RecordingLibrary.Copy.Kind, fraction: Double)? = nil, primary: RecordingLibrary.Copy.Kind = .standard,
        livePicture: (@MainActor () -> CGImage?)? = nil
    ) {
        self.recording = recording
        self.details = details
        self.export = export
        self.primary = primary
        self.livePicture = livePicture
    }

    /// The clips of a list of recordings, in `sort` order. The menu-bar panel and the
    /// workspace both build theirs here, so the two cannot drift. Only the recording in
    /// progress gets a `livePicture`, which its picture alone reads.
    package static func list(
        _ recordings: [Recording], sort: ClipSort, details: (Recording) -> ClipDetails,
        exporting: (Recording) -> (kind: RecordingLibrary.Copy.Kind, fraction: Double)?,
        primary: RecordingLibrary.Copy.Kind, livePicture: (@MainActor (Recording) -> CGImage?)?
    ) -> [Clip] {
        sort.sorted(recordings).map { recording in
            Clip(
                recording: recording, details: details(recording), export: exporting(recording), primary: primary,
                livePicture: recording.isInProgress ? livePicture.map { read in { read(recording) } } : nil)
        }
    }

    package static let shareHelp = "Share: other speeds, and full-size copies"
    package static let revealHelp = "Show in Finder"
    package static let playTitle = "Play"

    /// The day and time it started: "Dec 4 at 10:47 AM". VoiceOver reads it, and a flat list shows it.
    package var title: String {
        recording.created.map(Format.day) ?? recording.name
    }

    /// The bold line: what was on screen ("Figma · Menubar UI"), the one thing that tells
    /// clips apart at a glance. Before it is read, or without a context log, a plain word.
    /// The person's own title (`ClipNotes.title`) comes first.
    package var headline: String { recording.notes?.title ?? automaticHeadline }

    /// The headline without the person's title: what a title field shows while empty.
    package var automaticHeadline: String {
        details.context ?? (recording.isInProgress ? "Recording now" : "Clip")
    }

    /// Marked to keep (`ClipNotes.favorite`).
    package var isFavorite: Bool { recording.notes?.favorite == true }

    /// How long the recording ran: "22 min", or "16 s" under a minute. Nil while recording
    /// or for a recording that was not closed cleanly.
    package var recordedLength: String? {
        guard !recording.isInProgress, let seconds = recording.summary?.seconds else { return nil }
        return Format.length(seconds)
    }

    /// How long the play button's copy plays: "37 s". Nil while recording or for a
    /// recording that was not closed cleanly.
    package var playLength: String? {
        guard !recording.isInProgress, let frames = recording.summary?.frames else { return nil }
        return RecordingLibrary.lengthLabel(seconds: primary.seconds(masterFrames: frames, away: recording.away))
    }

    /// How long the share copy of `speed` plays, time away left out: "32 s". What a card's
    /// badge names beside the recorded length, whether or not that copy exists yet.
    package func playLength(at speed: ShareExporter.Speed) -> String? {
        guard !recording.isInProgress, let frames = recording.summary?.frames else { return nil }
        let kind = RecordingLibrary.Copy.Kind.share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight)
        return RecordingLibrary.lengthLabel(seconds: kind.seconds(masterFrames: frames, away: recording.away))
    }

    package var size: String { Format.size(recording.bytes) }

    /// What the clip is doing right now, if anything.
    package var state: String? {
        if recording.isInProgress { return details.context == nil ? nil : "recording now" }
        if let export, case .share = export.kind { return "Making a copy… \(Int(export.fraction * 100))%" }
        return nil
    }

    /// A small label beside the time: a warning, or a copy that already exists.
    package struct Tag: Equatable {
        package enum Kind { case warning, copy }
        package var text: String
        package var kind: Kind
        package var help: String
    }

    package static let notClosedHelp = "Not closed cleanly: OneHertz quit or was stopped while recording, and the last few seconds were not saved."
    package static let cutShortHelp = "The recording stopped by itself before you stopped it."

    /// "not closed" for a recording that was cut off, then one tag for each copy that exists.
    package var tags: [Tag] {
        var tags: [Tag] = []
        if !recording.isInProgress {
            if recording.summary == nil || recording.summary?.interruption == Recovery.interruption {
                tags.append(Tag(text: "not closed", kind: .warning, help: Self.notClosedHelp))
            } else if let reason = recording.summary?.interruption {
                tags.append(Tag(text: "cut short", kind: .warning, help: "\(Self.cutShortHelp) \(reason)"))
            }
        }
        return tags + made.map { Tag(text: $0, kind: .copy, help: $0 == "Full" ? "A full-size copy exists" : "A small copy at \($0) exists") }
    }

    /// The tags where there is no room for all of them: warnings, then the copies as one count.
    package var compactTags: [Tag] {
        let copies = tags.filter { $0.kind == .copy }
        guard copies.count > 1 else { return tags }
        return tags.filter { $0.kind == .warning } + [Tag(text: "\(copies.count) copies", kind: .copy, help: madeHelp ?? "")]
    }

    /// The text under the headline: when it started (the time alone under a day's heading)
    /// and what it is doing. The tags follow it.
    package func detail(grouped: Bool) -> String {
        let when = grouped ? recording.created.map { Format.time($0) } ?? recording.name : title
        return [when, state].compactMap { $0 }.joined(separator: " · ")
    }

    /// The whole line as a person reads it: "10:47 AM · [not closed] [60×]".
    package func detailLabel(grouped: Bool) -> String {
        ([detail(grouped: grouped)] + (tags.isEmpty ? [] : [tags.map { "[\($0.text)]" }.joined(separator: " ")])).joined(separator: " · ")
    }

    /// Under a minute, closed cleanly, no copy made, nothing noted about it: most likely a
    /// test. A day with several of these folds them into one row. A favorite, a clip with a
    /// title or one in a project is never folded away.
    package var isBrief: Bool {
        guard !recording.isInProgress, export == nil, recording.playable.isEmpty, recording.notes?.isEmpty ?? true,
              let summary = recording.summary, summary.interruption == nil else { return false }
        return summary.seconds < ClipSection.briefSeconds
    }

    /// The menu behind the share button. A recording that was not closed cleanly has no
    /// frame count to name the lengths by.
    package var copyMenu: CopyMenu {
        CopyMenu(masterFrames: recording.summary?.frames, away: recording.away)
    }

    package var canPlay: Bool { !recording.isInProgress && export == nil }

    /// The copies already made of this recording, as short marks: "60×", "120×" for the
    /// small ones by speed, "Full" when a full-size copy exists.
    package var made: [String] {
        let speeds = ShareExporter.Speed.allCases.filter { speed in
            recording.playable.contains { if case .share(speed, _) = $0 { true } else { false } }
        }
        let full = recording.playable.contains { if case .original = $0 { true } else { false } }
        return speeds.map { "\($0.rawValue)×" } + (full ? ["Full"] : [])
    }

    /// "Copies made: 60×, 120×", for a tooltip and VoiceOver. Nil when there are none.
    package var madeHelp: String? {
        made.isEmpty ? nil : "Copies made: \(made.joined(separator: ", "))"
    }

    package func isMade(_ kind: RecordingLibrary.Copy.Kind) -> Bool { recording.playable.contains(kind) }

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
            return "\(title). Recorded for \(Format.clock(summary.seconds)), \(size). The full-size copy plays in \(playLength)."
        }
        let skipped = recording.away?.skippedFrames ?? 0
        let away = skipped > 0 ? ", leaving out \(RecordingLibrary.lengthLabel(seconds: Double(skipped))) away" : ""
        let cut = summary.interruption == Recovery.interruption ? " Not closed cleanly: the last few seconds were not saved." : ""
        let copies = madeHelp.map { " \($0)." } ?? ""
        return "\(title). Recorded for \(Format.clock(summary.seconds)), \(size). The \(speed.rawValue)× copy plays in \(playLength)\(away).\(cut)\(copies)"
    }

    /// The clip as a person reads it, its menus included.
    package func labels(grouped: Bool = false) -> [String] {
        var lines = ["clip: \(headline)", "  \(recordedLength.map { "\($0) · " } ?? "")\(detailLabel(grouped: grouped))"]
        lines.append("  help: \(lengthHelp)")
        if recording.isInProgress {
            lines.append("  picture: live preview; on hover: folder (help: \(Self.revealHelp))")
            return lines
        }
        if !made.isEmpty { lines.append("  copies made: \(made.joined(separator: " "))") }
        lines.append("  click: \(export == nil ? "play" : "making a copy"); help: \(help(for: primary))")
        lines.append("  on hover: share menu (help: \(Self.shareHelp)), folder (help: \(Self.revealHelp))")
        for section in copyMenu.sections {
            lines.append("    \(section.title)")
            for item in section.items {
                lines.append("      \(isMade(item.kind) ? "✓ " : "")\(item.title)  (help: \(help(for: item.kind)))")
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

/// A clip in the grid: its picture with how long it ran, what was on screen, and when.
/// Click to play; under the pointer, share and folder. Size and copy lengths are in the help.
struct ClipCard: View {
    let clip: Clip
    let actions: ClipActions
    /// Under a day's heading the second line gives the time alone.
    let grouped: Bool
    @State private var isHovering: Bool

    init(clip: Clip, actions: ClipActions, grouped: Bool = false, hovering: Bool = false) {
        self.clip = clip
        self.actions = actions
        self.grouped = grouped
        _isHovering = State(initialValue: hovering)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            picture
            VStack(alignment: .leading, spacing: 1) {
                Text(clip.headline)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                // The time is never squeezed: a narrow card counts the copies instead of naming them.
                ViewThatFits(in: .horizontal) {
                    detailLine(clip.tags)
                    detailLine(clip.compactTags)
                    detailLine([])
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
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
        .accessibilityLabel("\(clip.headline), \(clip.title)")
        .accessibilityAction(named: Clip.playTitle) { if clip.canPlay { actions.play(clip.primary) } }
        .accessibilityAction(named: Clip.revealHelp) { actions.reveal() }
    }

    private func detailLine(_ tags: [Clip.Tag]) -> some View {
        HStack(spacing: 5) {
            Text(clip.detail(grouped: grouped))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
            ClipTags(tags: tags)
        }
    }

    private var picture: some View {
        // The frame comes first and everything is laid over it. A picture that fills is
        // larger than the frame, and badges placed with it were pushed past the edges and cut off.
        Color.clear
            .frame(height: ClipCard.pictureHeight)
            .overlay { ClipPicture(image: clip.details.picture, live: clip.livePicture) }
            .clipped()
            // The dimming and the play mark sit under the badge and buttons and take no
            // clicks, so Share and Show in Finder stay clickable, a copy in progress included.
            .overlay {
                ZStack {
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
            }
            // One thing rests on the picture: how long it ran, bottom right. The buttons
            // come in at the top only under the pointer.
            .overlay(alignment: .topLeading) {
                if clip.recording.isInProgress {
                    Pill {
                        HStack(spacing: 4) {
                            Circle().fill(Palette.recordRed).frame(width: 6, height: 6)
                            Text("Live")
                        }
                    }
                    .padding(6)
                    .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isHovering { ClipMenus.buttons(clip, actions).padding(6) }
            }
            .overlay(alignment: .bottomTrailing) {
                if let length = clip.recordedLength {
                    Pill { Text(length).font(.caption.weight(.semibold).monospacedDigit()) }
                        .padding(6)
                        .allowsHitTesting(false)
                }
            }
            .environment(\.colorScheme, .dark)
    }

    static let pictureHeight: CGFloat = 86
}

/// A clip in the list: a small picture, what was on screen, when and its size, and how long
/// it ran; under the pointer the length gives way to share and folder.
struct ClipRow: View {
    let clip: Clip
    let actions: ClipActions
    let grouped: Bool
    @State private var isHovering: Bool

    static let height: CGFloat = 48

    init(clip: Clip, actions: ClipActions, grouped: Bool = false, hovering: Bool = false) {
        self.clip = clip
        self.actions = actions
        self.grouped = grouped
        _isHovering = State(initialValue: hovering)
    }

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
                    Circle().fill(Palette.recordRed).frame(width: 8, height: 8)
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
                Text(clip.headline)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text("\(clip.detail(grouped: grouped)) · \(clip.size)")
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
        .accessibilityLabel("\(clip.headline), \(clip.title)")
        .accessibilityAction(named: Clip.playTitle) { if clip.canPlay { actions.play(clip.primary) } }
        .accessibilityAction(named: Clip.revealHelp) { actions.reveal() }
    }
}

/// A recording's picture, or a dark blank while it loads.
struct ClipPicture: View {
    let image: CGImage?
    /// Reads the live preview, here rather than in the panel, so a new one redraws this
    /// picture alone.
    var live: (@MainActor () -> CGImage?)? = nil

    var body: some View {
        let image = live?() ?? self.image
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
                    // A tick marks a copy that exists: choosing it plays it, the others are made first.
                    Button {
                        actions.play(item.kind)
                    } label: {
                        if clip.isMade(item.kind) {
                            Label(item.title, systemImage: "checkmark")
                        } else {
                            Text(item.title)
                        }
                    }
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

/// A clip's tags in a row: orange for a warning, the length's blue for a copy that exists.
struct ClipTags: View {
    let tags: [Clip.Tag]

    var body: some View {
        ForEach(tags, id: \.text) { tag in
            let colour = tag.kind == .warning ? Color.orange : Palette.length
            Text(tag.text)
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(tag.kind == .warning ? Palette.warningText : Palette.length)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(colour.opacity(0.14)))
                .help(tag.help)
                .accessibilityLabel(tag.help)
        }
    }
}

/// A clip's share or folder button. It lies on the clip's picture, so it is the one control
/// with a solid fill and a smaller size: 24 pt, the corner of a segment.
struct Chip: View {
    let systemName: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ControlMetrics.segmentRadius, style: .continuous)
        Image(systemName: systemName)
            .font(.paneFont(11, .semibold))
            .foregroundStyle(.primary)
            .frame(width: 24, height: 24)
            .background(shape.fill(Palette.controlOnPicture))
            .overlay(shape.strokeBorder(Palette.controlEdge))
            .contentShape(shape)
    }
}


/// A day's heading over its clips ("Today", with the day's total), or a gap for a list
/// sorted by length or size. The menu-bar panel and the workspace draw it the same way.
struct SectionHeading: View {
    let section: ClipSection

    var body: some View {
        if let title = section.title {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title).font(.callout.weight(.semibold))
                Text(section.total ?? "")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 2)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        } else {
            Color.clear.frame(height: 10)
        }
    }
}

/// One video being made of several recordings, and how far it has got (0 to 1).
package struct SessionExport: Equatable, Sendable {
    package var recordings: Set<Recording.ID>
    package var fraction: Double

    package init(recordings: Set<Recording.ID>, fraction: Double = 0) {
        self.recordings = recordings
        self.fraction = fraction
    }
}

/// Several clips as one video: which recordings go in, and the words on the button.
package enum SessionText {
    package static let title = "Export as One Video"

    /// The recordings of `clips` that can go into one video, oldest first, so it plays in
    /// the order things happened: closed recordings only. Fewer than two is no session.
    package static func recordings(_ clips: [Clip]) -> [Recording] {
        let closed = clips.map(\.recording).filter { !$0.isInProgress && $0.summary != nil }
        guard closed.count >= 2 else { return [] }
        return closed.sorted { ($0.created ?? .distantPast, $0.name) < ($1.created ?? .distantPast, $1.name) }
    }

    package static func help(count: Int, speed: ShareExporter.Speed, custom: Bool = false) -> String {
        "Make one \(speed.rawValue)× video of these \(count) clips, in \(custom ? "your order" : "the order they were recorded"), and show it in Finder. The clips stay as they are."
    }

    /// "Making one video… 40%".
    package static func progress(_ fraction: Double) -> String {
        "Making one video… \(Int((max(0, min(1, fraction)) * 100).rounded()))%"
    }

    package static let busyHelp = "Another video is being made"
}

/// The disclosure row under a day's heading that stands for its short clips: a chevron
/// right and "Show 3 clips under a minute" while they are folded, a chevron down and "Hide
/// …" once they are out. It stays in place, so it folds them away again.
struct FoldRow: View {
    let section: ClipSection
    let isUnfolded: Bool
    let toggle: () -> Void
    @State private var pointerIsOver = false

    var body: some View {
        let label = section.foldLabel(unfolded: isUnfolded)
        Button(action: toggle) {
            HStack(spacing: 5) {
                DisclosureChevron(isOpen: isUnfolded)
                Text(label)
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(.control(.quiet, fills: true, isOn: pointerIsOver, tint: pointerIsOver ? .primary : .secondary))
        .onHover { pointerIsOver = $0 }
        .help(isUnfolded ? ClipSection.hideHelp : ClipSection.showHelp)
        .accessibilityLabel(label)
        .accessibilityValue(isUnfolded ? "Expanded" : "Collapsed")
    }
}
