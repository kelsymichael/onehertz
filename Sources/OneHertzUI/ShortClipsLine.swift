import SwiftUI

/// After a day's cards: "4 clips under a minute · 1 min · Show", a quiet line of text. Pressed,
/// the day shows all its clips in their time order and the line reads "… · Hide". The menu-bar
/// panel keeps its `FoldRow`.
struct ShortClipsLine: View {
    let section: ClipSection
    let isUnfolded: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 3) {
                DisclosureChevron(isOpen: isUnfolded, size: 8.5)
                Text(section.shortLine(unfolded: isUnfolded)).lineLimit(1)
            }
            .font(.paneFont(11, .medium))
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isUnfolded ? ClipSection.hideHelp : ClipSection.showHelp)
        .accessibilityLabel(section.shortLineAccessibility(unfolded: isUnfolded))
    }
}
