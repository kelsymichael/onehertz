import OneHertzCore
import SwiftUI

/// The videos already made of a day's clips, as one small menu on the day's heading beside
/// the One Video button: "5 videos", newest first, each plays that file; then "Show in Made
/// Videos". It replaces the full-width rows that used to stand between the day's timeline and
/// its clips. Nothing here deletes a file.
struct VideosMenu: View {
    let copies: [SessionCopy]
    let play: @MainActor (URL) -> Void
    let showMade: () -> Void
    /// The icon alone, when the heading has no room for the count.
    var iconOnly = false

    static let showTitle = "Show in Made Videos"
    static let showHelp = "Switch the library to every video made so far"

    /// "5 videos", "1 video".
    static func title(count: Int) -> String { "\(count) \(count == 1 ? "video" : "videos")" }

    /// What an item says, from what a made video's row said: "Made Dec 10, 9:58 AM · 10 clips · 60×".
    static func itemTitle(_ copy: SessionCopy) -> String {
        [SessionRow.madeText(copy) ?? SessionText.rowTitle, SessionRow.detail(copy)].joined(separator: " · ")
    }

    static let playHelp = "Play this video"

    var body: some View {
        Menu {
            ForEach(copies) { copy in
                Button(Self.itemTitle(copy)) { play(copy.url) }
                    .help(Self.playHelp)
            }
            Divider()
            Button(Self.showTitle, action: showMade)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "film.stack").font(.paneFont(10.5, .medium))
                if !iconOnly {
                    Text(Self.title(count: copies.count)).lineLimit(1)
                    MenuChevron()
                }
            }
            .capsuleControl(iconOnly: iconOnly)
        }
        .controlMenu()
        .fixedSize()
        .help("The videos made of this day's clips")
        .accessibilityLabel(Self.title(count: copies.count))
    }

    /// The menu as a person reads it, for the labels.
    static func labelLine(_ copies: [SessionCopy]) -> String {
        "menu: \(title(count: copies.count)) (" + (copies.map { "\(itemTitle($0)) (help: \(playHelp))" } + [showTitle]).joined(separator: "; ") + ")"
    }
}

/// The right end of a day's heading: the videos menu and the One Video button. They step down
/// together, the menu to its icon and the button to its short words, then its icon, before
/// anything overlaps the day's name.
struct DayHeadingTools: View {
    let together: [Recording]
    let copies: [SessionCopy]
    let speed: ShareExporter.Speed
    let session: SessionExport?
    let existing: SessionCopy?
    let make: @MainActor ([Recording]) -> Void
    let play: @MainActor (URL) -> Void
    let showMade: () -> Void

    private static let steps: [(iconOnly: Bool, step: SessionButton.Step)] = [
        (false, .full), (false, .short), (true, .short), (true, .icon),
    ]

    var body: some View {
        if !together.isEmpty || !copies.isEmpty {
            ViewThatFits(in: .horizontal) {
                ForEach(0..<Self.steps.count, id: \.self) { index in
                    HStack(spacing: 6) {
                        if !copies.isEmpty {
                            VideosMenu(copies: copies, play: play, showMade: showMade, iconOnly: Self.steps[index].iconOnly)
                        }
                        if !together.isEmpty {
                            SessionButton(
                                recordings: together, speed: speed, session: session, existing: existing,
                                make: make, play: play, onlyStep: Self.steps[index].step)
                        }
                    }
                }
            }
        }
    }
}
