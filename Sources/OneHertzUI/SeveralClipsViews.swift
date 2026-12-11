import AppKit
import OneHertzCore
import SwiftUI

// What the window shows for several selected clips: a summary, a preview of one of them and
// "Export as One Video" in the inspector, and the summary and the button in one line in the
// selection bar. The preview is one clip at a time (the first in play order until a row or a
// segment is clicked): there is no one movie to play until the video is made.

/// The right column for several selected clips: how many and how long, a preview of one clip,
/// the speed, the one button, and the clips in the order the video plays them.
struct SeveralClipsInspector: View {
    let several: SeveralClips
    /// The one global share speed.
    let speed: ShareExporter.Speed
    /// The one video being made, of these clips or others.
    let session: SessionExport?
    /// The video already made of exactly these clips at this speed, if any: the button opens it.
    var existing: SessionCopy?
    let actions: MenuActions
    let now: Date
    let calendar: Calendar
    /// Hands back the usable clips' ids in a new play order; empty asks for the recorded
    /// order again. Nil draws the list with nothing to drag.
    var reorder: (@MainActor ([Recording.ID]) -> Void)? = nil
    /// The share copy a clip's preview plays, if one is made. The preview makes none.
    var playback: (Recording) -> ClipPlayback = { _ in .none }

    /// The clip the person picked to preview, by a click on its row or its segment. Kept
    /// while that clip stays selected; without it the first clip in play order is shown.
    @State private var picked: Recording.ID?

    /// The clip the preview shows: the picked one while it is among the usable clips, else
    /// the first in play order.
    static func previewed(_ several: SeveralClips, picked: Recording.ID?) -> Clip? {
        several.usable.first { $0.recording.id == picked } ?? several.usable.first
    }

    /// "Clip 2 of 3 · Figma · Menubar UI".
    static func previewCaption(_ several: SeveralClips, clip: Clip) -> String {
        let place = (several.usable.firstIndex { $0.recording.id == clip.recording.id } ?? 0) + 1
        return "Clip \(place) of \(several.usable.count) · \(clip.headline)"
    }
    static let previewHelp = "Click to preview this clip"

    static let caption = "Selected Clips"
    static let dragHint = "Drag to reorder"
    static let resetTitle = "Reset Order"
    static let resetHelp = "Put the clips back in the order they were recorded"

    /// The row being dragged: where it started and how far it has gone.
    struct Drag: Equatable {
        var id: Recording.ID
        var from: Int
        var offset: CGFloat
    }
    @State private var drag: Drag?

    /// A row's height and the distance from one row to the next: fixed, so a drag can tell
    /// which place it is over without measuring.
    static let rowHeight: CGFloat = 53
    static let rowPitch: CGFloat = 57

    /// The place a row dragged `offset` points from place `from` would land, among `count`.
    static func target(from: Int, offset: CGFloat, count: Int) -> Int {
        max(0, min(count - 1, from + Int((offset / rowPitch).rounded())))
    }

    /// How far the row at `index` stands aside for a row dragged from `from` to `target`.
    static func shift(index: Int, from: Int, target: Int) -> CGFloat {
        if from < index, index <= target { return -rowPitch }
        if target <= index, index < from { return rowPitch }
        return 0
    }
    static let recordedCaption = "Recorded"
    static let heading = "One Video"
    static let listHeading = "In This Video"
    static let leftOutHeading = "Left Out"

    /// The clip under the pointer, on the strip or in the list, so each marks the other.
    /// Only the segments and the rows' marks read it.
    @State private var link = HoverLink()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                let shown = Self.previewed(several, picked: picked)
                if let shown { preview(shown).padding(.top, 12) }
                let sequence = several.sequence(speed: speed)
                if sequence.count > 1 {
                    SequenceStrip(segments: sequence, link: link, shown: shown?.recording.id, pick: { picked = $0 }).padding(.top, 12)
                }
                HStack(spacing: 8) {
                    tile(Self.recordedCaption, several.recordedLength)
                    tile(ClipInspector.estimatedOutputCaption, several.estimatedOutput(speed: speed))
                }
                .padding(.top, 16)
                divided { exportSection }.padding(.top, 16)
                if let title = several.favoriteTitle {
                    divided {
                        VStack(alignment: .leading, spacing: 10) {
                            favoriteButton(title)
                            ProjectPicker(targets: several.usable.map(\.recording), actions: actions)
                        }
                    }.padding(.top, 16)
                }
                if !several.usable.isEmpty {
                    divided {
                        list(Self.listHeading, several.usable, numbers: sequence.count > 1 ? sequence : nil, canReorder: canReorder, shown: shown?.recording.id)
                    }.padding(.top, 16)
                }
                if !several.leftOut.isEmpty {
                    divided { list(Self.leftOutHeading, several.leftOut, numbers: nil, leftOut: true) }.padding(.top, 16)
                }
            }
            .padding(16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.inspector)
    }

    private func divided<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(Palette.line).frame(height: 1)
            content().padding(.top, 12)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.paneFont(10.5, .semibold)).tracking(0.525)
            .foregroundStyle(Palette.caption)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            caption(Self.caption)
            Text(several.summary)
                .font(.paneFont(13.5, .semibold).monospacedDigit()).lineLimit(1)
                .padding(.top, 2)
            Text(several.note)
                .font(.paneFont(11)).foregroundStyle(.secondary).lineLimit(2)
        }
        .accessibilityElement(children: .combine)
    }

    /// One clip's picture, or its share copy at the speed in use when one is made. A clip
    /// with no copy stays a picture: copies of single clips are made from one clip's inspector.
    private func preview(_ clip: Clip) -> some View {
        let playback = playback(clip.recording)
        let seconds: Double? = clip.recording.summary.flatMap { summary in
            playback.kind?.seconds(masterFrames: summary.frames, away: clip.recording.away)
        }
        return VStack(alignment: .leading, spacing: 6) {
            InspectorPlayer(
                picture: clip.details.picture, playback: playback, speed: speed, isMaking: false, make: {}, copySeconds: seconds
            )
            .canMake(false)
            Text(Self.previewCaption(several, clip: clip))
                .font(.paneFont(11).monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
        }
        .onAppear { actions.appear(clip.recording) }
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

    private var exportSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                caption(Self.heading)
                Spacer(minLength: 8)
                Text(ClipInspector.exportFormat).font(.paneFont(10.5)).foregroundStyle(.secondary)
            }
            SpeedSegments(speed: speed, fills: true, set: actions.setPlaySpeed)
            exportButton
        }
    }

    private var exportButton: some View {
        let disabled = several.isDisabled(session: session, existing: existing)
        let making = existing == nil && several.isMaking(session)
        return Button { openOrMake() } label: {
            HStack(spacing: 6) {
                if making, let session {
                    ProgressView(value: session.fraction).progressViewStyle(.circular).controlSize(.small).tint(.white)
                } else {
                    Image(systemName: existing == nil ? "film.stack" : "play.rectangle").font(.paneFont(12, .medium))
                }
                Text(several.buttonTitle(session: session, existing: existing)).monospacedDigit()
            }
        }
        .buttonStyle(.control(.prominent, height: .large, fills: true))
        .disabled(disabled)
        .help(several.help(speed: speed, session: session, existing: existing))
    }

    /// One button for the usable selected clips: all of them favorites, or none removed.
    private func favoriteButton(_ title: String) -> some View {
        let removing = several.allAreFavorites
        return Button { actions.setFavorite(several.usable.map(\.recording), !removing) } label: {
            HStack(spacing: 6) {
                Image(systemName: removing ? "star.slash" : "star").font(.paneFont(12))
                    .foregroundStyle(removing ? Palette.caption : Color.orange)
                Text(title)
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(.control(.standard, fills: true))
        .help(removing ? "Take these clips out of the Favorites list" : "Mark these clips as favorites")
    }

    private func openOrMake() {
        if let existing { actions.openSession(existing.url) } else { actions.makeSession(several.recordings) }
    }

    /// The clips as rows with their pictures. `numbers` are the strip's segments, in the
    /// same order as `clips`: a row's number chip has its segment's colour.
    /// The play order can be dragged: there is someone to hand it to and more than one clip.
    private var canReorder: Bool { reorder != nil && several.usable.count > 1 }

    private func list(
        _ heading: String, _ clips: [Clip], numbers: [SeveralClips.Segment]?, leftOut: Bool = false, canReorder: Bool = false,
        shown: Recording.ID? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: Self.rowPitch - Self.rowHeight) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                caption(heading)
                Spacer(minLength: 4)
                if canReorder {
                    if several.isCustomOrder {
                        Button(Self.resetTitle) { reorder?([]) }
                            .buttonStyle(.plain).font(.paneFont(10.5, .medium)).foregroundStyle(Color.accentColor)
                            .help(Self.resetHelp)
                    } else {
                        Text(Self.dragHint).font(.paneFont(10.5)).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.bottom, 4)
            ForEach(Array(clips.enumerated()), id: \.element.recording.id) { index, clip in
                let dragged = canReorder && drag?.id == clip.recording.id
                SequenceRow(
                    clip: clip, title: clip.headline, segment: numbers.flatMap { $0.indices.contains(index) ? $0[index] : nil },
                    when: SeveralClips.when(clip, now: now, calendar: calendar),
                    trailing: leftOut ? SeveralClips.leftOutReason(clip) : (clip.recordedLength ?? ""),
                    link: leftOut || drag != nil ? nil : link, showsGrip: canReorder, isLifted: dragged,
                    isShown: !leftOut && shown == clip.recording.id)
                    .frame(height: Self.rowHeight)
                    .offset(y: rowOffset(index: index, id: clip.recording.id, count: clips.count, canReorder: canReorder))
                    .zIndex(dragged ? 1 : 0)
                    .animation(dragged ? nil : .easeOut(duration: 0.16), value: drag)
                    .onTapGesture { if !leftOut { picked = clip.recording.id } }
                    .gesture(canReorder ? reorderGesture(index: index, id: clip.recording.id, count: clips.count) : nil)
                    .accessibilityAction(named: "Preview") { if !leftOut { picked = clip.recording.id } }
                    // An open hand over a row that can be dragged, closed on every row while one is.
                    .pointerStyle(canReorder ? (drag != nil ? .grabActive : .grabIdle) : nil)
                    .accessibilityAction(named: "Move Up") { if canReorder, index > 0 { reorder?(several.moved(from: index, to: index - 1)) } }
                    .accessibilityAction(named: "Move Down") {
                        if canReorder, index < clips.count - 1 { reorder?(several.moved(from: index, to: index + 1)) }
                    }
                    .opacity(leftOut ? 0.6 : 1)
                    // Asked for and never taken back: the same clip's card may be waiting on it too.
                    .onAppear { if !clip.recording.isInProgress { actions.appear(clip.recording) } }
            }
        }
    }

    private func rowOffset(index: Int, id: Recording.ID, count: Int, canReorder: Bool) -> CGFloat {
        guard canReorder, let drag else { return 0 }
        if drag.id == id {
            // The dragged row stays among the rows.
            return max(-CGFloat(drag.from) * Self.rowPitch, min(CGFloat(count - 1 - drag.from) * Self.rowPitch, drag.offset))
        }
        return Self.shift(index: index, from: drag.from, target: Self.target(from: drag.from, offset: drag.offset, count: count))
    }

    private func reorderGesture(index: Int, id: Recording.ID, count: Int) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { value in
                // The row keeps the place it started from until the drop, whatever redraws meanwhile.
                drag = Drag(id: id, from: drag?.id == id ? drag?.from ?? index : index, offset: value.translation.height)
            }
            .onEnded { value in
                let from = drag?.id == id ? drag?.from ?? index : index
                let to = Self.target(from: from, offset: value.translation.height, count: count)
                // The rows take their new places at once: sliding back while the order
                // changes under them would show each row twice over.
                var drop = Transaction()
                drop.disablesAnimations = true
                withTransaction(drop) {
                    drag = nil
                    if to != from { reorder?(several.moved(from: from, to: to)) }
                }
            }
    }

    static func labels(
        several: SeveralClips, speed: ShareExporter.Speed, session: SessionExport?, existing: SessionCopy? = nil, now: Date, calendar: Calendar,
        projects: [ProjectList.Project] = [], playback: (Recording) -> ClipPlayback = { _ in .none }
    ) -> [String] {
        var lines = [
            "caption: \(caption.uppercased())",
            "title: \(several.summary)",
            "subtitle: \(several.note)",
        ]
        if let shown = previewed(several, picked: nil) {
            lines.append("preview: \(previewCaption(several, clip: shown))")
            lines += InspectorPlayer.labels(playback: playback(shown.recording), speed: speed, canMake: false)
        } else {
            lines.append("no preview")
        }
        lines += [
            "\(recordedCaption): \(several.recordedLength)",
            "\(ClipInspector.estimatedOutputCaption): \(several.estimatedOutput(speed: speed))",
            "\(heading.uppercased()) / \(ClipInspector.exportFormat)",
            SeveralClipsBar.speedLabel(speed),
            SeveralClipsBar.buttonLabel(several, speed: speed, session: session, existing: existing),
        ]
        let sequence = several.sequence(speed: speed)
        if sequence.count > 1 {
            lines.append("strip: " + sequence.map { "\($0.number) \(Int(($0.fraction * 100).rounded()))%" }.joined(separator: " · "))
        }
        if let title = several.favoriteTitle {
            lines.append("button: \(title)")
            let shared = ProjectText.shared(several.usable.map(\.recording), in: projects)
            lines.append("\(ProjectText.caption) menu: \(ProjectText.pickerTitle(shared, in: projects)) (choices: \(ProjectText.choicesLabel(shared, in: projects)))")
        }
        if !several.usable.isEmpty {
            lines.append("\(listHeading.uppercased()):" + (several.usable.count > 1 ? " (\(several.isCustomOrder ? "button: \(resetTitle)" : dragHint))" : ""))
            lines += several.usable.enumerated().map { index, clip in
                "  \(index + 1). \(clip.headline) / \(SeveralClips.when(clip, now: now, calendar: calendar)) / \(clip.recordedLength ?? "")"
            }
        }
        if !several.leftOut.isEmpty {
            lines.append("\(leftOutHeading.uppercased()):")
            lines += several.leftOut.map {
                "  \($0.headline) / \(SeveralClips.when($0, now: now, calendar: calendar)) / \(SeveralClips.leftOutReason($0))"
            }
        }
        return lines
    }
}

/// The one video as a strip: a segment per clip in play order, as wide as the clip's share
/// of the video and in its lead app's colour (the day track's colours).
struct SequenceStrip: View {
    let segments: [SeveralClips.Segment]
    let link: HoverLink
    /// The clip a preview is showing, drawn at full strength; nil where there is no preview.
    var shown: Recording.ID? = nil
    /// A click on a segment: preview that clip. Nil where there is no preview.
    var pick: ((Recording.ID) -> Void)? = nil

    static let height: CGFloat = 30
    private static let inset: CGFloat = 4

    var body: some View {
        GeometryReader { proxy in
            let fit = SeveralClips.widths(segments.map(\.fraction), in: proxy.size.width - Self.inset * 2)
            HStack(spacing: fit.spacing) {
                ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                    if fit.widths.indices.contains(index) {
                        SequenceSegment(segment: segment, link: link, isShown: shown == segment.id, pick: pick)
                            .frame(width: fit.widths[index], height: Self.height - Self.inset * 2)
                    }
                }
            }
            .padding(Self.inset)
            .frame(width: proxy.size.width, alignment: .leading)
        }
        .frame(height: Self.height)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.well))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("The clips in this video, by length")
    }
}

/// One clip on the strip, with its number where there is room for it.
private struct SequenceSegment: View {
    let segment: SeveralClips.Segment
    let link: HoverLink
    var isShown = false
    var pick: ((Recording.ID) -> Void)? = nil

    var body: some View {
        let marked = link.id == segment.id || isShown
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        shape
            .fill(AppTint.color(segment.app))
            .opacity(marked ? 1 : 0.8)
            .overlay(shape.strokeBorder(Color.primary.opacity(marked ? 0.5 : 0), lineWidth: 1.5))
            .overlay {
                ViewThatFits(in: .horizontal) {
                    Text("\(segment.number)")
                        .font(.paneFont(10, .semibold).monospacedDigit()).foregroundStyle(.white)
                        .padding(.horizontal, 4).fixedSize()
                    Color.clear.frame(width: 0)
                }
            }
            .contentShape(Rectangle())
            .onHover { link.pointer(over: segment.id, $0) }
            .onTapGesture { pick?(segment.id) }
            .help(segment.help)
            .accessibilityElement()
            .accessibilityLabel(segment.help)
    }
}

/// One clip in the inspector's list: its picture with its number in the strip's colour,
/// what was on screen, when, and how long.
struct SequenceRow: View {
    /// Nil for a made video's recording that is no longer listed: a blank picture.
    let clip: Clip?
    let title: String
    /// Its segment on the strip; nil for a clip left out, or when there is no strip.
    let segment: SeveralClips.Segment?
    let when: String
    /// The recorded length, or why the clip is left out.
    let trailing: String
    let link: HoverLink?
    /// A grip at the row's end: the row can be dragged to another place.
    var showsGrip = false
    /// The row is being dragged: it stands on a card of its own.
    var isLifted = false
    /// The preview above is showing this clip: its picture is ringed.
    var isShown = false

    static let picture = CGSize(width: 72, height: 45)

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            ClipPicture(image: clip?.details.picture, live: clip?.livePicture)
                .frame(width: Self.picture.width, height: Self.picture.height)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(isShown ? Color.accentColor : Palette.line, lineWidth: isShown ? 2 : 1))
                .overlay(alignment: .topLeading) {
                    if let segment {
                        Text("\(segment.number)")
                            .font(.paneFont(9.5, .semibold).monospacedDigit()).foregroundStyle(.white)
                            .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
                            .background(Capsule().fill(AppTint.color(segment.app)))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: 1))
                            .offset(x: -5, y: -5)
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.paneFont(11.5, .medium)).lineLimit(1).truncationMode(.tail)
                Text(when).font(.paneFont(10.5).monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                Text(trailing).font(.paneFont(10.5).monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if showsGrip {
                Image(systemName: "line.3.horizontal")
                    .font(.paneFont(11, .medium)).foregroundStyle(Palette.caption.opacity(isLifted ? 1 : 0.7))
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4).padding(.horizontal, 6)
        .background {
            if isLifted {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.lifted)
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
            }
        }
        .background(SequenceRowMark(id: clip?.recording.id, link: link))
        .padding(.horizontal, -6)
        .contentShape(Rectangle())
        .onHover { over in if let id = clip?.recording.id { link?.pointer(over: id, over) } }
        .help(segment?.help ?? title)
        .accessibilityElement(children: .combine)
    }
}

/// The fill behind the row whose clip is under the pointer, here or on the strip.
private struct SequenceRowMark: View {
    let id: Recording.ID?
    let link: HoverLink?

    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.well).opacity(id != nil && link?.id == id ? 1 : 0)
    }
}

/// The bar at the bottom while the inspector is hidden and several clips are selected: how
/// many and how long, the speed, "Export as One Video" and "Inspect". It steps down as the
/// one-clip bar does (`SelectionBar.Arrangement`).
struct SeveralClipsBar: View {
    let several: SeveralClips
    let speed: ShareExporter.Speed
    let session: SessionExport?
    var existing: SessionCopy?
    let actions: MenuActions
    /// Shows the inspector.
    let inspect: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(SelectionBar.Arrangement.ordered.indices, id: \.self) { row(SelectionBar.Arrangement.ordered[$0]) }
        }
        // The whole height the panel gives it, less the surface's own margins.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .raisedBar()
        .accessibilityElement(children: .contain)
    }

    func row(_ arrangement: SelectionBar.Arrangement) -> some View {
        HStack(spacing: SelectionBar.gap) {
            Image(systemName: "film.stack")
                .font(.paneFont(13, .medium))
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 28)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.well))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(several.summary)
                    .font(.paneFont(12, .semibold).monospacedDigit())
                    .lineLimit(1)
                    .truncationMode(.tail)
                if arrangement.showsMetadata {
                    Text(several.note)
                        .font(.paneFont(10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(
                idealWidth: arrangement.showsMetadata ? SelectionBar.titleIdealWithMetadata : SelectionBar.titleIdeal, maxWidth: 320,
                alignment: .leading)
            Spacer(minLength: 0)
            BarSpeedControl(speed: speed, set: actions.setPlaySpeed, menu: arrangement.speedIsMenu)
            exportButton(icon: arrangement.exportIsIcon)
            BarInspectButton(icon: arrangement.inspectIsIcon, action: inspect)
        }
        .padding(.horizontal, 16)
    }

    private func exportButton(icon: Bool) -> some View {
        let disabled = several.isDisabled(session: session, existing: existing)
        let title = several.buttonTitle(session: session, existing: existing)
        return Button {
            if let existing { actions.openSession(existing.url) } else { actions.makeSession(several.recordings) }
        } label: {
            ControlLabel(icon ? nil : title, symbol: existing == nil ? "film.stack" : "play.rectangle").monospacedDigit()
        }
        .buttonStyle(.control(.prominent, width: icon ? ControlHeight.regular.points : nil))
        .fixedSize()
        .disabled(disabled)
        .help(several.help(speed: speed, session: session, existing: existing))
        .accessibilityLabel(title)
    }

    static func speedLabel(_ speed: ShareExporter.Speed) -> String {
        "speed: " + ShareExporter.Speed.allCases.map { $0 == speed ? "[\(WorkspaceText.speedName($0))]" : WorkspaceText.speedName($0) }.joined(separator: " ")
    }

    static func buttonLabel(_ several: SeveralClips, speed: ShareExporter.Speed, session: SessionExport?, existing: SessionCopy? = nil) -> String {
        "button: \(several.buttonTitle(session: session, existing: existing))\(several.isDisabled(session: session, existing: existing) ? " (disabled)" : "") (help: \(several.help(speed: speed, session: session, existing: existing)))"
    }

    static func labels(several: SeveralClips, speed: ShareExporter.Speed, session: SessionExport?, existing: SessionCopy? = nil) -> [String] {
        [
            "clips: \(several.summary)",
            "  \(several.note)",
            speedLabel(speed),
            buttonLabel(several, speed: speed, session: session, existing: existing),
            "button: \(SelectionBar.inspectTitle)",
        ]
    }
}
