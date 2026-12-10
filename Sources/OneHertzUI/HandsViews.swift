import AppKit
import OneHertzCore
import SwiftUI

extension Palette {
    /// Hands off in the inspector's activity strip: a violet apart from the accent's blue.
    static let handsOff = adaptive(
        light: NSColor(srgbRed: 0.545, green: 0.361, blue: 0.965, alpha: 1),
        dark: NSColor(srgbRed: 0.655, green: 0.545, blue: 0.98, alpha: 1))
}

/// The words of the inspector's activity section, from a recording's `Hands`.
package enum HandsText {
    /// Not "Activity": the sidebar's overview has an "Activity (14 days)" chart.
    package static let heading = "Hands"
    package static let estimateTag = "Estimate"
    package static let onTitle = "Hands on"
    package static let offTitle = "Hands off"
    package static let awayTitle = "Away"
    package static let agentTitle = "Agent input"

    package struct Row: Equatable {
        package var kind: Hands.Kind
        package var title: String
        package var value: String
    }

    /// "45 sec" under a minute, then to the minute: "24 min", "1 h 4 min".
    package static func length(_ seconds: Int) -> String {
        seconds < 60 ? "\(seconds) sec" : UsageStats.duration(Double(seconds))
    }

    /// Hands on and hands off always, the latter with its share of the time not away
    /// ("6 min · 18%"); agent input (counted) and away only when there was some.
    package static func rows(_ hands: Hands) -> [Row] {
        func value(_ kind: Hands.Kind) -> String {
            let seconds = hands.seconds(kind)
            let share = hands.share(kind).map { seconds > 0 ? " · \(max(1, Int(($0 * 100).rounded())))%" : "" } ?? ""
            return length(seconds) + share
        }
        var rows = [Row(kind: .on, title: onTitle, value: length(hands.seconds(.on)))]
        if hands.seconds(.agent) > 0 { rows.append(Row(kind: .agent, title: agentTitle, value: value(.agent))) }
        rows.append(Row(kind: .off, title: offTitle, value: value(.off)))
        if hands.seconds(.away) > 0 { rows.append(Row(kind: .away, title: awayTitle, value: length(hands.seconds(.away)))) }
        return rows
    }

    /// What hands off means, where it happened, and that it is an estimate.
    package static func note(_ hands: Hands) -> String {
        let counted = hands.seconds(.agent) > 0 ? "Agent input: software clicking, counted. " : ""
        guard hands.seconds(.off) > 0 else {
            return counted + "The screen never kept changing for \(Hands.minimumFrames) seconds without keyboard or pointer input."
        }
        return counted + estimate(hands)
    }

    private static func estimate(_ hands: Hands) -> String {
        let apps = hands.offApps.isEmpty ? "" : ", mostly in " + ListFormatter.localizedString(byJoining: hands.offApps)
        return "Hands off: the screen kept changing for \(Hands.minimumFrames) seconds or more with no keyboard or pointer input"
            + "\(apps). An agent at work and a video playing look the same."
    }

    package static func labels(_ hands: Hands?) -> [String] {
        guard let hands else { return [] }
        return [
            "\(heading.uppercased()) / \(estimateTag)",
            "hands: " + rows(hands).map { "\($0.title) \($0.value)" }.joined(separator: ", "),
            "hands note: \(note(hands))",
        ]
    }
}

/// The inspector's activity section: a strip the length of the recording coloured by who
/// was at work, the three totals, and a line saying what the estimate rests on.
struct HandsSection: View {
    let hands: Hands

    static func colour(_ kind: Hands.Kind) -> Color {
        switch kind {
        case .on: Palette.selection
        case .agent: Color.teal
        case .off: Palette.handsOff
        case .away: Palette.well
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(HandsText.heading.uppercased())
                    .font(.paneFont(10.5, .semibold)).tracking(0.525)
                    .foregroundStyle(Palette.caption)
                Spacer(minLength: 8)
                Text(HandsText.estimateTag).font(.paneFont(10.5)).foregroundStyle(.secondary)
            }
            strip.padding(.top, 10)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(HandsText.rows(hands), id: \.title) { row in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(Self.colour(row.kind)).frame(width: 8, height: 8)
                        Text(row.title).font(.paneFont(11))
                        Spacer(minLength: 8)
                        Text(row.value).font(.paneFont(11, .semibold))
                    }
                }
            }
            .padding(.top, 10)
            Text(HandsText.note(hands))
                .font(.paneFont(10)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
        .accessibilityElement(children: .combine)
    }

    /// One rectangle per span, by its share of the frames. A span narrower than a point is
    /// still drawn a point wide, so a short burst of hands off is not lost in a long clip.
    private var strip: some View {
        Canvas { context, size in
            let frames = max(1, hands.frames)
            for span in hands.spans {
                let x = size.width * CGFloat(span.frames.lowerBound) / CGFloat(frames)
                let width = max(1, size.width * CGFloat(span.frames.count) / CGFloat(frames))
                context.fill(Path(CGRect(x: x, y: 0, width: width, height: size.height)), with: .color(Self.colour(span.kind)))
            }
        }
        .frame(height: 10)
        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
    }
}
