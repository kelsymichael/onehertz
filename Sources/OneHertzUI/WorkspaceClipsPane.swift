import AppKit
import OneHertzCore
import SwiftUI

/// The centre column: a notice when there is one, the "CLIPS" header, then the clips under
/// their day headings, as a grid or a list. A click selects, a ⌘-click or ⇧-click selects
/// several, a double-click plays, a click on the empty space clears the selection. Brief clips fold into one row a day, except while
/// searching (the sections handed in already reflect that).
struct WorkspaceClipsPane: View {
    let notice: RecorderModel.Notice?
    /// Already filtered by the search.
    let sections: [ClipSection]
    /// True when there is nothing to list at all, as against nothing that matches.
    let isLibraryEmpty: Bool
    let query: String
    let layout: ClipLayout
    let selection: WorkspaceSelection
    /// A clip drawn hovered whatever the pointer does: for a tool that draws one state. The
    /// pointer itself is a card's own `@State`, so a hover never redraws the panel.
    let hovered: Recording.ID?
    /// Each section's clip ids, as handed in with the sections (made once with them).
    let sectionIDs: [[Recording.ID]]
    /// The days whose short clips are opened out.
    @Binding var unfolded: Set<Date>
    let actions: MenuActions
    let select: (Recording) -> Void
    let clearSelection: () -> Void
    /// Empties the search, for the no-match state.
    var clearQuery: () -> Void = {}
    /// The share copy the model would play for a recording (the inspector's answer).
    var playback: (Recording) -> ClipPlayback = { _ in .none }
    /// The share speed a card's button makes when there is no copy yet.
    var speed: ShareExporter.Speed = .x60
    /// Who is playing in the window: one movie at a time, shared with the inspector.
    var playing: PlaybackFocus?
    /// The one video being made of several clips, if any.
    var session: SessionExport?

    static let noMatchTitle = "No clips match"
    static let noMatchText = "Nothing here has all of those words. Clear the search field to see every clip."
    static let clearFilterTitle = "Clear Filter"
    static let heading = "Clips"
    static let headerHeight: CGFloat = 35
    static let sidePadding: CGFloat = 16

    var body: some View {
        VStack(spacing: 0) {
            if let notice {
                NoticeCard(notice: notice, actions: actions)
                    .padding(.horizontal, Self.sidePadding)
                    .padding(.vertical, 10)
            }
            header
            Rectangle().fill(Palette.line).frame(height: 1)
            if sections.isEmpty {
                empty
            } else {
                GeometryReader { proxy in
                    ScrollView {
                        content
                            .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
                            // Behind the clips, not around them: a click that lands on a clip never reaches it.
                            .background(Color.clear.contentShape(Rectangle()).onTapGesture { clearSelection() })
                    }
                }
            }
        }
        .background(Palette.canvas)
        // A filter, a sort or a layout change: no card keeps playing.
        .onChange(of: sectionIDs) { playing?.stopCards() }
        .onChange(of: layout) { playing?.stopCards() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(Self.heading)
                .textCase(.uppercase)
                .font(.paneFont(11.5, .semibold))
                .tracking(0.575)
                .foregroundStyle(.secondary)
            if let summary = WorkspaceClipText.summary(sections) {
                Text(summary)
                    .font(.paneFont(11.5).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Self.sidePadding)
        .frame(height: Self.headerHeight)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var content: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(sections) { section in
                let isUnfolded = section.day.map(unfolded.contains) ?? false
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    SectionHeading(section: section)
                    Spacer(minLength: 0)
                    // A day's clips as one video: all the clips under the heading, folded ones too.
                    let together = section.day == nil ? [] : SessionText.recordings(section.clips)
                    if !together.isEmpty {
                        SessionButton(recordings: together, speed: speed, session: session, make: actions.makeSession)
                    }
                }
                .padding(.horizontal, Self.sidePadding - 2)
                .padding(.top, section.title == nil ? 0 : 6)
                .padding(.bottom, section.title == nil ? 0 : 4)
                let clips = section.shown(unfolded: isUnfolded)
                if layout == .grid {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: WorkspaceMetrics.cardMinimumWidth), spacing: WorkspaceMetrics.cardGap, alignment: .top)],
                        alignment: .leading, spacing: WorkspaceMetrics.cardGap
                    ) {
                        ForEach(clips, id: \.recording.id) { clip in
                            WorkspaceClipCard(
                                clip: clip, isSelected: selection.isSelected(clip.recording), isHovered: hovered == clip.recording.id,
                                actions: actions, select: { select(clip.recording) },
                                playback: playback(clip.recording), speed: speed, focus: playing,
                                make: { actions.make(clip.recording, .share(speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight)) })
                        }
                    }
                    .padding(.horizontal, Self.sidePadding)
                } else {
                    VStack(spacing: 2) {
                        ForEach(clips, id: \.recording.id) { clip in
                            WorkspaceClipRow(
                                clip: clip, isSelected: selection.isSelected(clip.recording), isHovered: hovered == clip.recording.id,
                                actions: actions, select: { select(clip.recording) })
                        }
                    }
                    .padding(.horizontal, Self.sidePadding - 6)
                }
                if !section.folded.isEmpty {
                    FoldRow(section: section, isUnfolded: isUnfolded) {
                        guard let day = section.day else { return }
                        unfolded = isUnfolded ? unfolded.subtracting([day]) : unfolded.union([day])
                    }
                    .padding(.horizontal, Self.sidePadding)
                    .padding(.top, WorkspaceMetrics.cardGap)
                }
            }
            Color.clear.frame(height: 16)
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: isLibraryEmpty ? "film.stack" : "magnifyingglass")
                .font(.title)
                .foregroundStyle(.tertiary)
            Text(isLibraryEmpty ? ClipsPane.emptyTitle : Self.noMatchTitle).font(.headline)
            Text(isLibraryEmpty ? ClipsPane.emptyText : Self.noMatchText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if !isLibraryEmpty {
                Button(Self.clearFilterTitle, action: clearQuery)
                    .controlSize(.small)
                    .padding(.top, 6)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    static func labels(
        sections: [ClipSection], isLibraryEmpty: Bool, query: String, layout: ClipLayout, notice: RecorderModel.Notice?,
        selected: Set<Recording.ID> = [], speed: ShareExporter.Speed = .x60, session: SessionExport? = nil
    ) -> [String] {
        var lines: [String] = []
        if let notice { lines.append("notice: \(notice.text)") }
        lines.append("header: \(heading.uppercased())\(WorkspaceClipText.summary(sections).map { " · \($0)" } ?? "")")
        if sections.isEmpty {
            return lines + (isLibraryEmpty ? ClipsPane.emptyLabels : ["empty: \(noMatchTitle) for \"\(query)\" / \(noMatchText) / button: \(clearFilterTitle)"])
        }
        lines.append("layout: \(layout.rawValue); click selects, ⌘-click adds or removes, ⇧-click selects a range, double-click plays, click on empty space clears; hover or selected: round play button (grid)")
        for section in sections {
            if let title = section.title { lines.append("day: \(title) · \(section.total ?? "")") }
            let together = section.day == nil ? [] : SessionText.recordings(section.clips)
            if !together.isEmpty {
                if let session, session.recordings == Set(together.map(\.id)) {
                    lines.append("  \(SessionText.progress(session.fraction))")
                } else {
                    lines.append("  button: \(SessionText.title)\(session == nil ? "" : " (dimmed)") (help: \(session == nil ? SessionText.help(count: together.count, speed: speed) : SessionText.busyHelp))")
                }
            }
            for clip in section.shown(unfolded: false) {
                let isSelected = selected.contains(clip.recording.id)
                lines.append("clip: \(clip.headline)\(isSelected ? " [selected]" : "")")
                if layout == .grid {
                    lines.append("  \(clip.recordedLength.map { "\($0) · " } ?? "")\(WorkspaceClipText.infoLabel(clip))")
                } else {
                    lines.append("  \(clip.recordedLength.map { "\($0) · " } ?? "")\(clip.detail(grouped: true)) · \(clip.size)\(clip.tags.isEmpty ? "" : " " + clip.tags.map { "[\($0.text)]" }.joined(separator: " "))")
                }
                if layout == .grid, let line = CardPlayMode.mode(for: clip, speed: speed).label(speed: speed) { lines.append("  \(line)") }
                if let export = clip.export { lines.append("  making a copy: \(Int((export.fraction * 100).rounded()))%") }
                if clip.recording.isInProgress { lines.append("  picture: live preview") }
                lines.append("  help: \(clip.lengthHelp)")
                lines.append("  \(WorkspaceClipText.menuLabel(clip))")
            }
            if !section.folded.isEmpty {
                let names = section.clips.filter { section.folded.contains($0.recording.id) }.map { "\($0.headline) \($0.recordedLength ?? "")" }
                lines.append("folded: \(section.foldTitle) (help: \(ClipSection.showHelp)): \(names.joined(separator: ", "))")
            }
        }
        return lines
    }
}

