import OneHertzCore
import SwiftUI

/// The right column for a selected made video ("One video" row): what it is, the two
/// times that differ (how long was recorded, how long the video plays at its speed), Play
/// and Show in Finder, and the clips in the order it plays them. It reads only the row's
/// `SessionCopy` and the clips already listed; no file is opened and no player is made.
struct SessionInspector: View {
    let copy: SessionCopy
    let sources: [Source]
    let actions: MenuActions

    /// One recording that went into the video, as far as the list knows it.
    struct Source: Equatable {
        var title: String
        var when: String
        var length: String
        /// The listed clip, for its picture and its part of the strip; nil when not listed.
        var clip: Clip?

        static func == (a: Source, b: Source) -> Bool {
            (a.title, a.when, a.length, a.clip?.recording.id) == (b.title, b.when, b.length, b.clip?.recording.id)
        }
    }

    /// The clip under the pointer, on the strip or in the list.
    @State private var link = HoverLink()

    /// The video's strip: only when every recording in it is still listed, since a share
    /// of the video cannot be drawn for one whose length is not known.
    static func sequence(_ copy: SessionCopy, _ sources: [Source]) -> [SeveralClips.Segment] {
        let clips = sources.compactMap(\.clip)
        guard clips.count == sources.count, clips.count > 1 else { return [] }
        return SeveralClips.sequence(of: clips, speed: ShareExporter.Speed(rawValue: copy.speed) ?? .x60)
    }

    static let caption = "One Video"
    static let recordedCaption = "Recorded"
    static let playsCaption = "Plays"
    static let playTitle = "Play"
    static let revealTitle = "Show in Finder"
    static let listHeading = "In This Video"
    static let noRecordNote =
        "This video was made before OneHertz kept a note of what went into each one, so only what its file name says is known."

    /// "10 clips · 60×".
    static func title(_ copy: SessionCopy) -> String {
        "\(copy.clipCount) \(copy.clipCount == 1 ? "clip" : "clips") · \(copy.speed)×"
    }

    /// "Made Dec 10, 1:28 PM"; without a time, that it is unknown.
    static func subtitle(_ copy: SessionCopy) -> String { SessionRow.madeText(copy) ?? "Made at an unknown time" }

    /// "1 h 4 min": the clips' recorded time added up. Nil without a sidecar.
    static func recorded(_ copy: SessionCopy) -> String? { copy.record.map { Format.length($0.recordedSeconds) } }

    /// "1 min 4 sec at 60×": how long the video plays. Nil without a sidecar.
    static func plays(_ copy: SessionCopy) -> String? {
        copy.record.map {
            "\(WorkspaceText.duration($0.videoSeconds >= 60 ? $0.videoSeconds.rounded() : $0.videoSeconds)) at \($0.speed)×"
        }
    }

    /// "1080p · 4 MB".
    static func file(_ copy: SessionCopy) -> String {
        "\(copy.record?.height ?? copy.nameFacts.height)p · \(Format.size(copy.bytes))"
    }

    /// The video's recordings in play order, each as the listed clip of that name; one that
    /// is not listed (filtered out, or gone from the library) by the moment its name gives.
    static func sources(of copy: SessionCopy, clips: [Clip], now: Date, calendar: Calendar) -> [Source] {
        guard let names = copy.record?.sources else { return [] }
        var byName: [String: Clip] = [:]
        for clip in clips { byName[clip.recording.name] = clip }
        return names.map { name in
            if let clip = byName[name] {
                return Source(
                    title: clip.headline, when: SeveralClips.when(clip, now: now, calendar: calendar), length: clip.recordedLength ?? "",
                    clip: clip)
            }
            let when = SessionPlacement.date(named: name, calendar: calendar).map {
                "\(Format.dayTitle(calendar.startOfDay(for: $0), now: now, calendar: calendar)) \(Format.time($0))"
            }
            return Source(title: when ?? name, when: "Not in the list", length: "")
        }
    }

    static func labels(_ copy: SessionCopy, sources: [Source]) -> [String] {
        var lines = ["caption: \(caption.uppercased())", "title: \(title(copy))", "subtitle: \(subtitle(copy))"]
        if let recorded = recorded(copy) { lines.append("\(recordedCaption): \(recorded)") }
        if let plays = plays(copy) { lines.append("\(playsCaption): \(plays)") }
        lines.append("file: \(file(copy))")
        lines.append("button: \(playTitle) (help: \(SessionText.playHelp))")
        lines.append("button: \(revealTitle) (help: \(SessionText.revealHelp))")
        if copy.record == nil { lines.append("note: \(noRecordNote)") }
        let sequence = sequence(copy, sources)
        if !sequence.isEmpty {
            lines.append("strip: " + sequence.map { "\($0.number) \(Int(($0.fraction * 100).rounded()))%" }.joined(separator: " · "))
        }
        if !sources.isEmpty {
            lines.append("\(listHeading.uppercased()):")
            lines += sources.enumerated().map { "  \($0 + 1). \($1.title) / \($1.when) / \($1.length)" }
        }
        return lines
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // The row's own mark: this is a file that exists, not a selection still being arranged.
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "film.stack")
                        .font(.paneFont(15, .medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.selectionFill))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        caption(Self.caption)
                        Text(Self.title(copy)).font(.paneFont(13.5, .semibold).monospacedDigit()).lineLimit(1).padding(.top, 2)
                        Text(Self.subtitle(copy)).font(.paneFont(11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
                let sequence = Self.sequence(copy, sources)
                if !sequence.isEmpty {
                    SequenceStrip(segments: sequence, link: link).padding(.top, 12)
                }
                if let recorded = Self.recorded(copy), let plays = Self.plays(copy) {
                    HStack(spacing: 8) {
                        tile(Self.recordedCaption, recorded)
                        tile(Self.playsCaption, plays)
                    }
                    .padding(.top, 16)
                }
                divided {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(Self.file(copy)).font(.paneFont(10.5).monospacedDigit()).foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            button(Self.playTitle, symbol: "play.fill", prominent: true, help: SessionText.playHelp) {
                                actions.openSession(copy.url)
                            }
                            button(Self.revealTitle, symbol: "folder", prominent: false, help: SessionText.revealHelp) {
                                actions.revealSession(copy.url)
                            }
                        }
                        if copy.record == nil {
                            Text(Self.noRecordNote).font(.paneFont(11)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.top, 16)
                if !sources.isEmpty {
                    divided { list }.padding(.top, 16)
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

    private func tile(_ caption: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(caption).font(.paneFont(10)).foregroundStyle(Palette.caption)
            Text(value).font(.paneFont(11, .semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private func button(_ title: String, symbol: String, prominent: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ControlLabel(title, symbol: symbol)
        }
        .buttonStyle(.control(prominent ? .prominent : .quiet, height: .large, fills: true))
        .help(help)
    }

    private var list: some View {
        let sequence = Self.sequence(copy, sources)
        return VStack(alignment: .leading, spacing: 4) {
            caption(Self.listHeading).padding(.bottom, 4)
            ForEach(Array(sources.enumerated()), id: \.offset) { index, source in
                SequenceRow(
                    clip: source.clip, title: source.title, segment: sequence.indices.contains(index) ? sequence[index] : nil,
                    when: source.when, trailing: source.length, link: link)
                    .opacity(source.clip == nil ? 0.6 : 1)
                    .onAppear { if let recording = source.clip?.recording, !recording.isInProgress { actions.appear(recording) } }
            }
        }
    }
}
