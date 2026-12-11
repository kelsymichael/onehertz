import Observation
import OneHertzCore
import SwiftUI

/// Where a day's clips fall on the clock: one block per clip, from when it started for as
/// long as it recorded. Made from each clip's start and length alone (the app's name, once
/// its context is read, picks the colour); no file is opened. A pause or a sleep makes a
/// recording end later on the clock than its block does: the block is recorded time.
package struct DayTimeline: Equatable {
    package struct Block: Identifiable, Equatable {
        package let id: Recording.ID
        /// Where it starts and how much of the track it covers, both 0 to 1.
        package let start: Double
        package let length: Double
        /// The app in front the longest, nil until the clip's context is read.
        package let app: String?
        package let isLive: Bool
        /// "Figma · Menubar UI · 9:55 AM · 41 s"
        package let help: String
    }

    /// The hours the track runs between, counted from the start of the day.
    package let firstHour: Int
    package let lastHour: Int
    package let blocks: [Block]
    /// Where the present moment is on today's track; nil on any other day.
    package let now: Double?

    /// What the track shows unless a clip lies outside it; then it grows to the hour.
    package static let usualHours = 6...22
    /// A clip of a few seconds would be a hairline on a sixteen-hour track.
    package static let minimumBlockWidth: CGFloat = 4

    package static func make(_ clips: [Clip], day: Date, now: Date, calendar: Calendar) -> DayTimeline {
        var spans: [(clip: Clip, start: Double, end: Double)] = []
        for clip in clips {
            guard let created = clip.recording.created else { continue }
            let start = max(0, created.timeIntervalSince(day) / 3600)
            let seconds = clip.recording.isInProgress ? max(0, now.timeIntervalSince(created)) : clip.recording.summary?.seconds ?? 0
            // One that runs past midnight is cut at the end of its day.
            spans.append((clip, min(start, 24), min(24, start + seconds / 3600)))
        }
        let nowHour = calendar.isDate(day, inSameDayAs: now) ? min(24, max(0, now.timeIntervalSince(day) / 3600)) : nil
        var first = usualHours.lowerBound
        var last = usualHours.upperBound
        for span in spans {
            first = min(first, Int(span.start.rounded(.down)))
            last = max(last, Int(span.end.rounded(.up)))
        }
        if let nowHour {
            first = min(first, Int(nowHour.rounded(.down)))
            last = max(last, Int(nowHour.rounded(.up)))
        }
        last = min(24, max(last, first + 1))
        let hours = Double(last - first)
        let blocks = spans.sorted { $0.start < $1.start }.map { span in
            let recording = span.clip.recording
            let words = [span.clip.headline, recording.created.map(Format.time), span.clip.recordedLength].compactMap { $0 }
            return Block(
                id: recording.id, start: (span.start - Double(first)) / hours, length: (span.end - span.start) / hours,
                app: span.clip.details.apps.first, isLive: recording.isInProgress, help: words.joined(separator: " · "))
        }
        return DayTimeline(firstHour: first, lastHour: last, blocks: blocks, now: nowHour.map { ($0 - Double(first)) / hours })
    }

    /// The hours that get a line and a label: every third on a long track, fewer steps on a short one.
    package var tickHours: [Int] {
        let span = lastHour - firstHour
        let step = span > 12 ? 3 : (span > 6 ? 2 : 1)
        return stride(from: firstHour, through: lastHour, by: step).map { $0 }
    }

    package func fraction(hour: Int) -> Double { Double(hour - firstHour) / Double(lastHour - firstHour) }

    /// "6 AM", "12 PM": the hour as this Mac writes it.
    package static func hourLabel(_ hour: Int, day: Date, calendar: Calendar) -> String {
        guard let date = calendar.date(byAdding: .hour, value: hour, to: day) else { return "\(hour)" }
        var style = Date.FormatStyle.dateTime.hour()
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    /// The track as a person reads it.
    package func labels(day: Date, calendar: Calendar) -> [String] {
        let hours = "\(Self.hourLabel(firstHour, day: day, calendar: calendar)) to \(Self.hourLabel(lastHour, day: day, calendar: calendar))"
        var lines = ["timeline: \(DayTimelineBand.title) · \(hours)\(now == nil ? "" : " · now line")"]
        lines += blocks.map { "  block: \($0.help)\($0.isLive ? " [recording]" : "") at \(Int(($0.start * 100).rounded()))%" }
        return lines
    }
}

/// A closed day in one row: its longest clips as small pictures, the apps that led its
/// clips, and what needs a look.
package struct DaySummary {
    /// Up to two apps and the recorded time of the clips each led. Names only.
    package let apps: [(name: String, seconds: Double)]
    /// The longest clips, in the order the day lists them.
    package let pictured: [Clip]
    /// How many clips have no picture in the row.
    package let more: Int
    /// "1 not closed", "2 cut short".
    package let warnings: [String]

    package static let pictures = 3

    package static func make(_ section: ClipSection, pictures: Int = DaySummary.pictures) -> DaySummary {
        func seconds(_ clip: Clip) -> Double { clip.recording.isInProgress ? 0 : clip.recording.summary?.seconds ?? 0 }
        var byApp: [String: Double] = [:]
        for clip in section.clips { if let app = clip.details.apps.first { byApp[app, default: 0] += seconds(clip) } }
        let apps = byApp.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(2).map { (name: $0.key, seconds: $0.value) }
        // A recording in progress is always pictured: it is what is happening.
        let ranked = section.clips.enumerated().sorted {
            ($0.element.recording.isInProgress ? Double.infinity : seconds($0.element), -$0.offset)
                > ($1.element.recording.isInProgress ? Double.infinity : seconds($1.element), -$1.offset)
        }
        let kept = Set(ranked.prefix(pictures).map(\.offset))
        let pictured = section.clips.enumerated().filter { kept.contains($0.offset) }.map(\.element)
        var counts: [(text: String, count: Int)] = []
        for tag in section.clips.flatMap(\.tags) where tag.kind == .warning {
            if let index = counts.firstIndex(where: { $0.text == tag.text }) { counts[index].count += 1 } else { counts.append((tag.text, 1)) }
        }
        return DaySummary(
            apps: apps, pictured: pictured, more: section.clips.count - pictured.count, warnings: counts.map { "\($0.count) \($0.text)" })
    }

    /// "Figma 1 h 2 min · Claude 26 min"
    package var appsLine: String? {
        apps.isEmpty ? nil : apps.map { "\($0.name) \(Format.length($0.seconds))" }.joined(separator: " · ")
    }

    package var labels: [String] {
        var lines: [String] = []
        if !warnings.isEmpty { lines.append("  warnings: \(warnings.joined(separator: " · "))") }
        lines.append("  pictures: " + pictured.map { clip in
            "\(clip.headline) (\([clip.recording.created.map(Format.time), clip.recordedLength].compactMap { $0 }.joined(separator: ", ")))"
        }.joined(separator: "; ") + (more > 0 ? "; \(DayRow.moreLabel(more))" : ""))
        if let appsLine { lines.append("  apps: \(appsLine)") }
        return lines
    }
}

/// Which days are open. Every day starts open; with "Collapse Earlier Days" on, only the day
/// at the head of the list is, and every day while a search or a filter is on (a match
/// should not hide in a closed row). A day the person opened or closed stays that way for
/// the session, until the option changes.
package enum DayRows {
    package static func isOpen(_ day: Date, index: Int, choices: [Date: Bool], filtering: Bool, collapsesEarlier: Bool = false) -> Bool {
        choices[day] ?? (!collapsesEarlier || index == 0 || filtering)
    }

    /// The View menu's "Collapse Earlier Days": tells the setting and lets go of the days the
    /// person opened or closed by hand, so the option decides them all again.
    @MainActor
    static func applyCollapse(_ on: Bool, choices: inout [Date: Bool], set: @MainActor (Bool) -> Void) {
        choices = [:]
        set(on)
    }

    package static func toggleLabel(_ title: String, isOpen: Bool) -> String { "\(isOpen ? "Close" : "Open") \(title)" }
}

/// A colour per app, the same every launch: a block on the track and the dot beside the
/// app's name match. A hash of the name picks it, so two apps can share one.
enum AppTint {
    static let colors: [Color] = [.purple, .orange, .green, .blue, .pink, .teal, .indigo, .brown]

    static func index(_ name: String) -> Int {
        var hash: UInt32 = 5381
        for scalar in name.unicodeScalars { hash = hash &* 33 &+ scalar.value }
        return Int(hash % UInt32(colors.count))
    }

    static func color(_ name: String?) -> Color {
        name.map { colors[index($0)] } ?? Color.secondary.opacity(0.6)
    }
}

/// The clip under the pointer, on the track or among the cards, so each can mark the other.
/// Only the block and a card's ring read it: a hover redraws those leaves, not the pane.
@MainActor
@Observable
package final class HoverLink {
    package var id: Recording.ID?

    package init() {}

    func pointer(over id: Recording.ID, _ isOver: Bool) {
        if isOver { self.id = id } else if self.id == id { self.id = nil }
    }
}

/// The ring a card gets while the pointer is on its block.
struct LinkRing: View {
    let id: Recording.ID
    let link: HoverLink?
    let radius: CGFloat

    var body: some View {
        if link?.id == id {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Palette.selection.opacity(0.55), lineWidth: 1.5)
                .allowsHitTesting(false)
        }
    }
}

/// One clip on the track.
private struct TrackBlock: View {
    let block: DayTimeline.Block
    let isSelected: Bool
    let link: HoverLink?
    let select: (() -> Void)?

    var body: some View {
        let marked = isSelected || link?.id == block.id
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        shape
            .fill(block.isLive ? Color.red : AppTint.color(block.app))
            .opacity(marked ? 1 : 0.8)
            .overlay(shape.strokeBorder(isSelected ? Palette.selection : Color.primary.opacity(marked ? 0.5 : 0), lineWidth: 1.5))
            .contentShape(Rectangle())
            .onHover { link?.pointer(over: block.id, $0) }
            .onTapGesture { select?() }
            .help(block.help)
            .accessibilityElement()
            .accessibilityLabel(block.help)
            .accessibilityAddTraits(select == nil ? [] : .isButton)
            // A tap gesture is not a press to VoiceOver: say what a press does.
            .accessibilityAction { select?() }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The track itself: a well, a faint line per labelled hour, the blocks and, today, a red
/// line at the present moment. `select` nil draws it as a picture (a closed day's rhythm).
struct DayTrack: View {
    let timeline: DayTimeline
    var isSelected: (Recording.ID) -> Bool = { _ in false }
    var link: HoverLink?
    var select: ((Recording.ID) -> Void)?
    var height: CGFloat = 28

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let inset: CGFloat = height > 12 ? 4 : 2
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: min(7, height / 2), style: .continuous).fill(Palette.well)
                ForEach(timeline.tickHours.dropFirst().dropLast(timeline.tickHours.last == timeline.lastHour ? 1 : 0), id: \.self) { hour in
                    Rectangle().fill(Palette.line).frame(width: 1, height: height)
                        .offset(x: timeline.fraction(hour: hour) * width)
                }
                ForEach(timeline.blocks) { block in
                    let blockWidth = min(width, max(DayTimeline.minimumBlockWidth, block.length * width))
                    TrackBlock(
                        block: block, isSelected: isSelected(block.id), link: select == nil ? nil : link,
                        select: select.map { select in { select(block.id) } })
                        .frame(width: blockWidth, height: height - inset * 2)
                        .offset(x: min(block.start * width, width - blockWidth))
                        .allowsHitTesting(select != nil)
                }
                if let now = timeline.now {
                    Capsule().fill(Color.red).frame(width: 2, height: height + 6)
                        .offset(x: min(max(0, now * width - 1), width - 2))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: width, height: height, alignment: .leading)
        }
        .frame(height: height)
    }
}

/// The hour labels under a track, the first and last held inside its ends.
struct DayTrackHours: View {
    let timeline: DayTimeline
    let day: Date
    let calendar: Calendar
    var size: CGFloat = 10

    private static let slot: CGFloat = 56

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            // A narrow track labels every other hour it marks.
            let all = timeline.tickHours
            let hours = CGFloat(all.count) * Self.slot > width ? all.enumerated().filter { $0.offset % 2 == 0 }.map(\.element) : all
            ZStack(alignment: .leading) {
                ForEach(hours, id: \.self) { hour in
                    let x = timeline.fraction(hour: hour) * width
                    let isFirst = hour == timeline.firstHour
                    let isLast = hour == timeline.lastHour
                    Text(DayTimeline.hourLabel(hour, day: day, calendar: calendar))
                        .font(.paneFont(size).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(width: Self.slot, alignment: isFirst ? .leading : (isLast ? .trailing : .center))
                        .offset(x: isFirst ? x : (isLast ? x - Self.slot : x - Self.slot / 2))
                }
            }
            .frame(width: width, alignment: .leading)
        }
        .frame(height: size + 4)
        .accessibilityHidden(true)
    }
}

/// A day is one surface, open or closed: its heading at the head, then a closed day's row,
/// or an open day's track and clips. The open day's parts stay separate rows of the lazy
/// stack (cards are made as they scroll in), so each part draws its share of the surface:
/// the fill, and the edge on the sides it ends.
enum DaySurface {
    enum Part { case whole, top, middle, bottom }
    static let radius: CGFloat = 12
    /// From the pane's edge to the surface, and from the surface's edge to what it holds.
    static let inset: CGFloat = 10
    static let padding: CGFloat = 10

    static func shape(_ part: Part) -> UnevenRoundedRectangle {
        let top = part == .whole || part == .top ? radius : 0
        let bottom = part == .whole || part == .bottom ? radius : 0
        return UnevenRoundedRectangle(
            topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous)
    }
}

extension View {
    /// This view as a part of a day's surface, as wide as the pane allows.
    func daySurface(_ part: DaySurface.Part) -> some View {
        // The edge of a side that joins the next part is drawn past the bounds and cut off.
        let joinsAbove: CGFloat = part == .middle || part == .bottom ? -1 : 0
        let joinsBelow: CGFloat = part == .middle || part == .top ? -1 : 0
        return padding(.horizontal, DaySurface.padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DaySurface.shape(part).fill(Palette.strip))
            .overlay(
                Color.clear
                    .overlay(
                        DaySurface.shape(part).strokeBorder(Palette.edge, lineWidth: 1)
                            .padding(.top, joinsAbove).padding(.bottom, joinsBelow))
                    .clipped()
                    .allowsHitTesting(false))
            .padding(.horizontal, DaySurface.inset)
    }
}

/// An open day's timeline: "When it happened", the track and its hours, on the day's own
/// surface with no box of its own. A click on a block selects its clip; the pointer on a
/// block rings its card, and on a card marks its block.
struct DayTimelineBand: View {
    let timeline: DayTimeline
    let day: Date
    let calendar: Calendar
    var isSelected: (Recording.ID) -> Bool = { _ in false }
    var link: HoverLink?
    var select: (Recording.ID) -> Void = { _ in }

    static let title = "When it happened"
    static let hint = "Click a block to select its clip"

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Self.title).font(.paneFont(11, .semibold)).foregroundStyle(.secondary)
                Text(Self.hint).font(.paneFont(11)).foregroundStyle(.tertiary).lineLimit(1)
                Spacer(minLength: 0)
            }
            DayTrack(timeline: timeline, isSelected: isSelected, link: link, select: select)
            DayTrackHours(timeline: timeline, day: day, calendar: calendar)
        }
    }
}

/// A closed day's small picture of one clip: when it started, how long it ran.
private struct DayThumb: View {
    let clip: Clip
    let isSelected: Bool
    let link: HoverLink?
    let actions: MenuActions
    let select: () -> Void

    static let width: CGFloat = 104
    static let height: CGFloat = 65

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        ClipPicture(image: clip.details.picture, live: clip.livePicture)
            .frame(width: Self.width, height: Self.height)
            .clipped()
            .overlay(alignment: .topLeading) {
                if let created = clip.recording.created { badge(Format.time(created)).padding(4) }
            }
            .overlay(alignment: .bottomTrailing) {
                if let length = clip.recordedLength { badge(length).padding(4) }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(isSelected ? Palette.selection : Palette.edge, lineWidth: isSelected ? 2 : 1))
            .overlay(LinkRing(id: clip.recording.id, link: link, radius: 7))
            .contentShape(shape)
            .onHover { link?.pointer(over: clip.recording.id, $0) }
            .onTapGesture(count: 2) {
                select()
                if clip.canPlay { actions.play(clip.recording, clip.primary) }
            }
            .simultaneousGesture(TapGesture().onEnded { select() })
            .onAppear { actions.appear(clip.recording) }
            .onDisappear { actions.disappear(clip.recording) }
            .contextMenu { WorkspaceClipText.menu(clip, actions) }
            .help("\(clip.headline) · \(clip.lengthHelp)")
            .accessibilityElement()
            .accessibilityLabel("\(clip.headline), \(clip.title)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { select() }
            .accessibilityAction(named: Clip.playTitle) { if clip.canPlay { actions.play(clip.recording, clip.primary) } }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.paneFont(9, .semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color.black.opacity(0.7)))
            .allowsHitTesting(false)
    }
}

/// What a closed day shows under its heading: pictures of its longest clips, a count of the
/// rest, the apps that led and the day's rhythm. Fewer pictures, then no rhythm, when narrow.
struct DayRow: View {
    let section: ClipSection
    let summary: DaySummary
    let timeline: DayTimeline
    let day: Date
    let calendar: Calendar
    let isSelected: (Recording.ID) -> Bool
    let link: HoverLink?
    let actions: MenuActions
    let select: (Recording) -> Void
    /// Opens the day, from the "+5" tile.
    let open: () -> Void
    /// The small track under the apps: the grid's, not the list's.
    var showsTrack = true

    static let rhythmTitle = "Day rhythm"
    static func moreLabel(_ count: Int) -> String { "+\(count) more" }
    static let rhythmWidth: CGFloat = 220

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(pictures: 3, rhythm: true)
            row(pictures: 2, rhythm: true)
            row(pictures: 1, rhythm: true)
            row(pictures: 2, rhythm: false)
            row(pictures: 1, rhythm: false)
        }
        // The apps and the blocks' colours come from each clip's context; the pictures ask for their own.
        .onAppear { for clip in section.clips where !clip.recording.isInProgress { actions.wantContext(clip.recording) } }
    }

    private func row(pictures: Int, rhythm: Bool) -> some View {
        let shown = Array(summary.pictured.prefix(pictures))
        let more = section.clips.count - shown.count
        return HStack(alignment: .center, spacing: 8) {
            ForEach(shown, id: \.recording.id) { clip in
                DayThumb(
                    clip: clip, isSelected: isSelected(clip.recording.id), link: link, actions: actions,
                    select: { select(clip.recording) })
            }
            if more > 0 {
                Button(action: open) {
                    Text("+\(more)")
                        .font(.paneFont(11, .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: DayThumb.height)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.well))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open this day to see its other \(more == 1 ? "clip" : "\(more) clips")")
                .accessibilityLabel(Self.moreLabel(more))
            }
            Spacer(minLength: 12)
            if rhythm {
                VStack(alignment: .leading, spacing: 4) {
                    apps
                    if showsTrack {
                        DayTrack(timeline: timeline, isSelected: isSelected, height: 8)
                        DayTrackHours(timeline: timeline, day: day, calendar: calendar, size: 9)
                    }
                }
                .frame(width: Self.rhythmWidth, alignment: showsTrack ? .leading : .trailing)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(showsTrack ? Self.rhythmTitle : "Apps")\(summary.appsLine.map { ": \($0)" } ?? "")")
            }
        }
    }

    @ViewBuilder
    private var apps: some View {
        if summary.apps.isEmpty {
            if showsTrack { Text(Self.rhythmTitle).font(.paneFont(10.5)).foregroundStyle(.tertiary) }
        } else {
            HStack(spacing: 8) {
                ForEach(summary.apps, id: \.name) { app in
                    HStack(spacing: 4) {
                        Circle().fill(AppTint.color(app.name)).frame(width: 6, height: 6)
                        Text(app.name).font(.paneFont(10.5, .medium)).lineLimit(1)
                        Text(Format.length(app.seconds)).font(.paneFont(10.5).monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    }
                }
            }
        }
    }
}
