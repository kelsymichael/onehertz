import Foundation
import OneHertzCore
import SwiftUI

// One video made of several recordings, as the window shows it: the button on a day's
// heading ("One Video · 10 clips → 1 min", or "Open One Video" when it is already made),
// and a row at the head of the day for each video made from it. The facts come from the
// sidecar `SessionRecord` beside each file, read where the model reads the library, never
// in a view body.

extension SessionText {
    package static let headingTitle = "One Video"
    package static let openTitle = "Open One Video"
    package static let rowTitle = "One video"
    package static let playHelp = "Play this video"
    package static let revealHelp = "Show this video in Finder"

    /// About how long one video of `recordings` plays at `speed`, from the recorded lengths,
    /// less the time away where it has been measured. The real one can be shorter still.
    package static func estimatedSeconds(_ recordings: [Recording], speed: ShareExporter.Speed) -> Double {
        let kind = RecordingLibrary.Copy.Kind.share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight)
        return recordings.reduce(0.0) { $0 + kind.seconds(masterFrames: $1.summary?.frames ?? 0, away: $1.away) }
    }

    /// "One Video · 10 clips → 1 min at 60×". The heading beside it gives the recorded time,
    /// so the speed says this one is how long the video plays. An estimate of a minute or
    /// more is in whole seconds.
    package static func headingLabel(count: Int, seconds: Double, speed: Int? = nil) -> String {
        let plays = WorkspaceText.duration(seconds >= 60 ? seconds.rounded() : seconds)
        return "\(headingTitle) · \(count) clips → \(plays)" + (speed.map { " at \($0)×" } ?? "")
    }

    static let estimateNote = "The length is an estimate from the recorded time; time away is left out, so it can be shorter."

    package static func openHelp(count: Int, speed: Int) -> String {
        "Open the one video already made of these \(count) clips at \(speed)×."
    }

    /// The heading button's help: what it makes (with the estimate's caveat), or what it opens.
    package static func headingHelp(count: Int, speed: ShareExporter.Speed, existing: SessionCopy?) -> String {
        if let existing { return openHelp(count: count, speed: existing.speed) }
        return "\(help(count: count, speed: speed)) \(estimateNote)"
    }
}

/// Which made video is the one a set of recordings would make.
package enum SessionMatch {
    /// The newest session whose sidecar names exactly `recordings` (in the order given, which
    /// is the order the video plays), made at `speed` and the standard height. A file with no
    /// sidecar never matches: its name does not say which recordings went into it.
    package static func existing(for recordings: [Recording], speed: ShareExporter.Speed, in sessions: [SessionCopy]) -> SessionCopy? {
        guard recordings.count >= 2, !sessions.isEmpty else { return nil }
        let names = recordings.map(\.name)
        return sessions.first {
            guard let record = $0.record else { return false }
            return record.sources == names && record.speed == speed.rawValue
                && record.height == RecordingLibrary.Copy.Kind.standardHeight
        }
    }
}

/// Which day's heading each session sits under, and which sessions a filter keeps.
package enum SessionPlacement {
    /// The sessions to draw under each day (the day's start), newest first. Only with a
    /// date sort, which has day headings. A session goes under the day of its first
    /// recording (when that recording is gone, the day its name gives), when that day is
    /// listed. With a filter on, it shows only if one of its recordings is listed under that day.
    package static func rows(
        sessions: [SessionCopy], sections: [ClipSection], recordings: [Recording],
        sort: ClipSort, filtering: Bool, calendar: Calendar
    ) -> [Date: [SessionCopy]] {
        guard !sessions.isEmpty, sort == .newest || sort == .oldest else { return [:] }
        var byDay: [Date: ClipSection] = [:]
        for section in sections { if let day = section.day { byDay[day] = section } }
        var created: [String: Date] = [:]
        for recording in recordings { if let date = recording.created { created[recording.name] = date } }
        var placed: [Date: [SessionCopy]] = [:]
        for session in sessions {
            guard let date = created[session.firstSource] ?? Self.date(named: session.firstSource, calendar: calendar) else { continue }
            let day = calendar.startOfDay(for: date)
            guard let section = byDay[day] else { continue }
            if filtering {
                let sources = Set(session.record?.sources ?? [session.firstSource])
                guard section.clips.contains(where: { sources.contains($0.recording.name) }) else { continue }
            }
            placed[day, default: []].append(session)
        }
        return placed.mapValues { list in
            list.sorted { ($0.made ?? .distantPast, $0.url.lastPathComponent) > ($1.made ?? .distantPast, $1.url.lastPathComponent) }
        }
    }

    /// "2026-12-09_09-05-12", a recording's folder name, as the moment it began.
    static func date(named name: String, calendar: Calendar) -> Date? {
        guard let match = name.wholeMatch(of: /([0-9]{4})-([0-9]{2})-([0-9]{2})_([0-9]{2})-([0-9]{2})-([0-9]{2})/) else { return nil }
        var parts = DateComponents()
        parts.year = Int(match.1)
        parts.month = Int(match.2)
        parts.day = Int(match.3)
        parts.hour = Int(match.4)
        parts.minute = Int(match.5)
        parts.second = Int(match.6)
        return calendar.date(from: parts)
    }
}

/// "One Video · 10 clips → 1 min" on a day's heading, a bordered capsule like Inspect. It
/// steps down to "One Video" and then its icon, so it never squeezes the heading. When the
/// video is already made it reads "Open One Video" and plays that file. While one is made
/// it reads how far it has got.
struct SessionButton: View {
    let recordings: [Recording]
    let speed: ShareExporter.Speed
    /// The session being made, of these recordings or others.
    let session: SessionExport?
    /// The made video these recordings would make, if there is one.
    var existing: SessionCopy?
    let make: @MainActor ([Recording]) -> Void
    var play: @MainActor (URL) -> Void = { _ in }
    /// Draws only this step, when a heading steps the button and its neighbour down together.
    var onlyStep: Step?

    enum Step: CaseIterable { case full, short, icon }

    private var isMine: Bool { session.map { $0.recordings == Set(recordings.map(\.id)) } ?? false }

    /// The words at each step; nil for the icon alone.
    static func title(_ step: Step, count: Int, seconds: Double, opens: Bool, speed: Int? = nil) -> String? {
        switch (step, opens) {
        case (.full, true), (.short, true): SessionText.openTitle
        case (.full, false): SessionText.headingLabel(count: count, seconds: seconds, speed: speed)
        case (.short, false): SessionText.headingTitle
        case (.icon, _): nil
        }
    }

    var body: some View {
        if isMine, let session {
            Text(SessionText.progress(session.fraction))
                .font(.paneFont(11).monospacedDigit())
                .foregroundStyle(.secondary)
        } else {
            let seconds = SessionText.estimatedSeconds(recordings, speed: speed)
            let help = session == nil
                ? SessionText.headingHelp(count: recordings.count, speed: speed, existing: existing)
                : (existing == nil ? SessionText.busyHelp : SessionText.headingHelp(count: recordings.count, speed: speed, existing: existing))
            // An existing video opens whatever else is being made.
            let off = session != nil && existing == nil
            ViewThatFits(in: .horizontal) {
                ForEach(onlyStep.map { [$0] } ?? Step.allCases, id: \.self) { step in
                    capsule(step, seconds: seconds)
                }
            }
            .disabled(off)
            .help(help)
        }
    }

    private func capsule(_ step: Step, seconds: Double) -> some View {
        let text = Self.title(step, count: recordings.count, seconds: seconds, opens: existing != nil, speed: speed.rawValue)
        return Button {
            if let existing { play(existing.url) } else { make(recordings) }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: existing == nil ? "film.stack" : "play.rectangle").font(.paneFont(10.5, .medium))
                if let text { Text(text).lineLimit(1) }
            }
            .capsuleControl(iconOnly: text == nil)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text ?? SessionText.headingTitle)
    }

    /// The button as a person reads it, for the labels.
    static func labelLine(
        recordings: [Recording], speed: ShareExporter.Speed, session: SessionExport?, existing: SessionCopy?
    ) -> String {
        let busy = session != nil && existing == nil
        let words = title(
            .full, count: recordings.count, seconds: SessionText.estimatedSeconds(recordings, speed: speed), opens: existing != nil,
            speed: speed.rawValue) ?? ""
        let help = busy ? SessionText.busyHelp : SessionText.headingHelp(count: recordings.count, speed: speed, existing: existing)
        return "button: \(words)\(busy ? " (dimmed)" : "") (help: \(help))"
    }
}

/// A made video, as a full-width row at the head of its day: a stacked-film mark, "One
/// video", how many clips, how long, at what speed, when it was made, and Play and Show in
/// Finder. Nothing here deletes it.
struct SessionRow: View {
    let copy: SessionCopy
    /// Selected: the inspector shows this video.
    var isSelected = false
    /// The video's recordings that are still listed, in play order: the row's pictures.
    var clips: [Clip] = []
    /// Asks for a clip's picture when the row comes into view.
    var appear: @MainActor (Recording) -> Void = { _ in }
    var select: @MainActor () -> Void = {}
    var play: @MainActor (URL) -> Void = { _ in }
    var reveal: @MainActor (URL) -> Void = { _ in }

    static func detail(_ copy: SessionCopy) -> String {
        var parts = ["\(copy.clipCount) \(copy.clipCount == 1 ? "clip" : "clips")"]
        if let seconds = copy.record?.videoSeconds { parts.append(WorkspaceText.duration(seconds)) }
        parts.append("\(copy.speed)×")
        return parts.joined(separator: " · ")
    }

    /// "Made Dec 10, 9:58 AM"; nil when the time is unknown.
    static func madeText(_ copy: SessionCopy) -> String? {
        copy.made.map { "Made \($0.formatted(.dateTime.month(.abbreviated).day().hour().minute()))" }
    }

    static func labels(_ copy: SessionCopy, selected: Bool = false) -> [String] {
        var lines = ["session: \(SessionText.rowTitle) · \(detail(copy))\(madeText(copy).map { " · \($0)" } ?? "")\(selected ? " (selected)" : "")"]
        lines.append("  button: Play (help: \(SessionText.playHelp))")
        lines.append("  button: Show in Finder (help: \(SessionText.revealHelp))")
        return lines
    }

    var body: some View {
        HStack(spacing: 10) {
            mark
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(SessionText.rowTitle).font(.paneFont(12.5, .semibold)).lineLimit(1)
                    if let made = Self.madeText(copy) {
                        Text(made).font(.paneFont(11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Text(Self.detail(copy))
                    .font(.paneFont(11.5).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            if !clips.isEmpty {
                // As many pictures as the row has room for beside its words; none at the narrowest.
                ViewThatFits(in: .horizontal) {
                    ForEach(Self.filmSteps, id: \.self) { count in
                        SessionFilm(clips: clips, total: copy.clipCount, shown: count)
                    }
                    Color.clear.frame(width: 0, height: 0)
                }
                .padding(.trailing, 4)
                .onAppear { for clip in clips.prefix(Self.filmSteps[0]) where !clip.recording.isInProgress { appear(clip.recording) } }
            }
            iconButton("play.fill", label: "Play", help: SessionText.playHelp) { play(copy.url) }
            iconButton("folder", label: "Show in Finder", help: SessionText.revealHelp) { reveal(copy.url) }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.card))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? Palette.selection : Palette.line, lineWidth: isSelected ? 2 : 1))
        // The row selects; its two buttons keep their own presses.
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture { select() }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// How many pictures the film shows, widest first.
    static let filmSteps = [6, 4, 2, 1]

    private var mark: some View {
        Image(systemName: "film.stack")
            .font(.paneFont(15, .medium))
            .foregroundStyle(Color.accentColor)
            .frame(width: 34, height: 34)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.selectionFill))
            .accessibilityHidden(true)
    }

    private func iconButton(_ symbol: String, label: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.paneFont(11.5, .semibold))
                .foregroundStyle(.primary.opacity(0.8))
                .frame(width: 30, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.well))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label)
    }
}

/// A made video's clips as one strip of film: the first few pictures in play order, joined,
/// then "+4" when there are more. A picture of what went in, not a control.
struct SessionFilm: View {
    let clips: [Clip]
    /// How many clips the video holds, listed or not.
    let total: Int
    /// How many pictures to draw at most.
    let shown: Int

    static let frame = CGSize(width: 58, height: 36)

    var body: some View {
        let pictured = Array(clips.prefix(shown))
        let more = total - pictured.count
        HStack(spacing: 1.5) {
            ForEach(pictured, id: \.recording.id) { clip in
                ClipPicture(image: clip.details.picture)
                    .frame(width: Self.frame.width, height: Self.frame.height)
                    .clipped()
            }
            if more > 0 {
                Text("+\(more)")
                    .font(.paneFont(11, .semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.9))
                    .frame(width: 34, height: Self.frame.height)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.black.opacity(0.82)))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .fixedSize()
        .accessibilityHidden(true)
    }
}
