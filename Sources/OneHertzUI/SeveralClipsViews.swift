import AppKit
import OneHertzCore
import SwiftUI

// What the window shows for several selected clips: a summary and "Export as One Video" in
// the inspector, and the same in one line in the selection bar. No player: there is no one
// movie to play until the video is made, and that lands in Finder.

/// The right column for several selected clips: how many and how long, the speed, the one
/// button, and the clips in the order the video plays them.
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

    static let caption = "Selected Clips"
    static let recordedCaption = "Recorded"
    static let heading = "One Video"
    static let listHeading = "In This Video"
    static let leftOutHeading = "Left Out"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                HStack(spacing: 8) {
                    tile(Self.recordedCaption, several.recordedLength)
                    tile(ClipInspector.estimatedOutputCaption, several.estimatedOutput(speed: speed))
                }
                .padding(.top, 16)
                divided { exportSection }.padding(.top, 16)
                if !several.usable.isEmpty {
                    divided { list(Self.listHeading, several.usable, numbered: true) }.padding(.top, 16)
                }
                if !several.leftOut.isEmpty {
                    divided { list(Self.leftOutHeading, several.leftOut, numbered: false) }.padding(.top, 16)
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
            Picker(MenuSettings.speedTitle, selection: Binding(get: { speed }, set: { actions.setPlaySpeed($0) })) {
                ForEach(ShareExporter.Speed.allCases, id: \.self) { Text(WorkspaceText.speedName($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .help(MenuSettings.speedTitle)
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
                Text(several.buttonTitle(session: session, existing: existing)).font(.paneFont(12.5, .medium)).monospacedDigit()
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity).frame(height: 35)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.accentColor))
            .opacity(disabled ? 0.55 : 1)
            .shadow(color: .black.opacity(0.05), radius: 0.5, y: 1)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(several.help(speed: speed, session: session, existing: existing))
    }

    private func openOrMake() {
        if let existing { actions.openSession(existing.url) } else { actions.makeSession(several.recordings) }
    }

    private func list(_ heading: String, _ clips: [Clip], numbered: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            caption(heading)
            ForEach(Array(clips.enumerated()), id: \.element.recording.id) { index, clip in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if numbered {
                        Text("\(index + 1)")
                            .font(.paneFont(10.5, .medium).monospacedDigit())
                            .foregroundStyle(Palette.caption)
                            .frame(minWidth: 14, alignment: .trailing)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(clip.headline).font(.paneFont(11.5, .medium)).lineLimit(1).truncationMode(.tail)
                        Text(SeveralClips.when(clip, now: now, calendar: calendar))
                            .font(.paneFont(10.5).monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Text(numbered ? (clip.recordedLength ?? "") : SeveralClips.leftOutReason(clip))
                        .font(.paneFont(10.5).monospacedDigit()).foregroundStyle(.secondary)
                        .fixedSize()
                }
                .opacity(numbered ? 1 : 0.6)
                .accessibilityElement(children: .combine)
            }
        }
    }

    static func labels(
        several: SeveralClips, speed: ShareExporter.Speed, session: SessionExport?, existing: SessionCopy? = nil, now: Date, calendar: Calendar
    ) -> [String] {
        var lines = [
            "caption: \(caption.uppercased())",
            "title: \(several.summary)",
            "subtitle: \(several.note)",
            "\(recordedCaption): \(several.recordedLength)",
            "\(ClipInspector.estimatedOutputCaption): \(several.estimatedOutput(speed: speed))",
            "\(heading.uppercased()) / \(ClipInspector.exportFormat)",
            SeveralClipsBar.speedLabel(speed),
            SeveralClipsBar.buttonLabel(several, speed: speed, session: session, existing: existing),
            "no player",
        ]
        if !several.usable.isEmpty {
            lines.append("\(listHeading.uppercased()):")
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
        // The whole height the panel gives it: a surface only as tall as its controls
        // floated as a band with the canvas above and below.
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
            HStack(spacing: 6) {
                Image(systemName: existing == nil ? "film.stack" : "play.rectangle").font(.paneFont(11, .semibold))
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
            .opacity(disabled ? 0.5 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .fixedSize()
        }
        .buttonStyle(.plain)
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
