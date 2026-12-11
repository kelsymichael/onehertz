import Foundation
import OneHertzCore

/// A stretch of the clip list under one heading. Sorted by date, the clips of one day with
/// that day's total; sorted by length or size, the whole list with no heading.
package struct ClipSection: Identifiable {
    package let id: Int
    /// The day the clips started on; nil for a flat list.
    package let day: Date?
    /// "Today", "Yesterday", "Wed, Dec 2".
    package let title: String?
    /// "47 min · 5 clips": the lengths of the clips under the heading, added up.
    package let total: String?
    package let clips: [Clip]
    /// The clips folded into one row until the person opens it: two or more brief ones.
    package let folded: Set<Recording.ID>

    /// A clip shorter than this, closed cleanly and never copied, counts as brief.
    package static let briefSeconds = 60.0

    /// "2 clips under a minute": what the row that stands for the folded clips is about.
    package var foldTitle: String { "\(folded.count) clips under a minute" }
    /// Their lengths added up ("1 min"), nil when none has a length to read.
    package var foldDuration: String? {
        let seconds = clips.filter { folded.contains($0.recording.id) && !$0.recording.isInProgress }
            .reduce(0.0) { $0 + ($1.recording.summary?.seconds ?? 0) }
        return seconds > 0 ? Format.length(seconds) : nil
    }
    /// What the row says: "Show 3 clips under a minute · 1 min", or "Hide …" once they are out.
    package func foldLabel(unfolded: Bool) -> String {
        "\(unfolded ? "Hide" : "Show") \(foldTitle)" + (foldDuration.map { " · \($0)" } ?? "")
    }
    /// The window's quiet line after a day's cards: "4 clips under a minute · 1 min · Show",
    /// "… · Hide" once they are out among the others.
    package func shortLine(unfolded: Bool) -> String {
        foldTitle + (foldDuration.map { " · \($0)" } ?? "") + " · " + (unfolded ? "Hide" : "Show")
    }
    /// What VoiceOver reads for that line: the same as the fold row says.
    package func shortLineAccessibility(unfolded: Bool) -> String { foldLabel(unfolded: unfolded) }
    package static let showHelp = "Show these short clips"
    package static let hideHelp = "Fold the short clips away again"

    /// The clips to draw: all of them, or all but the folded ones.
    package func shown(unfolded: Bool) -> [Clip] {
        unfolded ? clips : clips.filter { !folded.contains($0.recording.id) }
    }

    /// `clips`, already in `sort` order, under day headings when the order is by date.
    /// A recording in progress comes first whatever the order, so with the oldest first it
    /// gets a heading of its own. With `foldsShort` off no clip is folded.
    package static func sections(_ clips: [Clip], sort: ClipSort, now: Date, calendar: Calendar, foldsShort: Bool = true) -> [ClipSection] {
        guard sort == .newest || sort == .oldest else {
            return clips.isEmpty ? [] : [ClipSection(id: 0, day: nil, title: nil, total: nil, clips: clips, folded: [])]
        }
        var runs: [(day: Date?, clips: [Clip])] = []
        for clip in clips {
            let day = clip.recording.created.map { calendar.startOfDay(for: $0) }
            if let last = runs.last, last.day == day {
                runs[runs.count - 1].clips.append(clip)
            } else {
                runs.append((day, [clip]))
            }
        }
        return runs.enumerated().map { index, run in
            let brief = run.clips.filter(\.isBrief).map(\.recording.id)
            return ClipSection(
                id: index, day: run.day,
                title: run.day.map { Format.dayTitle($0, now: now, calendar: calendar) } ?? "No date",
                total: total(run.clips), clips: run.clips, folded: foldsShort && brief.count >= 2 ? Set(brief) : [])
        }
    }

    static func total(_ clips: [Clip]) -> String {
        let seconds = clips.reduce(0.0) { $0 + ($1.recording.isInProgress ? 0 : $1.recording.summary?.seconds ?? 0) }
        let count = clips.count == 1 ? "1 clip" : "\(clips.count) clips"
        return seconds > 0 ? "\(Format.length(seconds)) · \(count)" : count
    }

    /// The section as a person reads it.
    package var labels: [String] {
        var lines: [String] = []
        if let title { lines.append("day: \(title) · \(total ?? "")") }
        for clip in shown(unfolded: false) { lines += clip.labels(grouped: day != nil) }
        if !folded.isEmpty {
            let names = clips.filter { folded.contains($0.recording.id) }.map { "\($0.headline) \($0.recordedLength ?? "")" }
            lines.append("folded: \(foldLabel(unfolded: false)) (help: \(Self.showHelp)): \(names.joined(separator: ", "))")
        }
        return lines
    }
}
