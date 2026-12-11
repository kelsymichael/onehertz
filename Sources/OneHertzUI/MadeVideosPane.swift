import OneHertzCore
import SwiftUI

/// The centre column when the library panel has "Made Videos" chosen: every video made of
/// several clips, newest first, as the same rows the days show. A click selects one for the
/// inspector; Play and Show in Finder are on the row. It reads the list the model already
/// holds, opens no file and deletes nothing.
struct MadeVideosPane: View {
    let notice: RecorderModel.Notice?
    let sessions: [SessionCopy]
    let selected: SessionCopy.ID?
    /// The listed clips, for the rows' pictures.
    var clips: [Clip] = []
    let actions: MenuActions
    let select: (SessionCopy) -> Void
    let clearSelection: () -> Void

    static let heading = "Made Videos"
    static let emptyTitle = "No Videos Made Yet"
    static let emptyText = "Select two or more clips, or use a day's One Video button, to make one video of several clips."

    /// "3 videos · 120 MB"; nil with none.
    static func summary(_ sessions: [SessionCopy]) -> String? {
        guard !sessions.isEmpty else { return nil }
        let bytes = sessions.reduce(0) { $0 + $1.bytes }
        return "\(sessions.count) \(sessions.count == 1 ? "video" : "videos") · \(Format.size(bytes))"
    }

    var body: some View {
        VStack(spacing: 0) {
            if let notice {
                NoticeCard(notice: notice, actions: actions)
                    .padding(.horizontal, WorkspaceClipsPane.sidePadding)
                    .padding(.vertical, 10)
            }
            HStack(spacing: 8) {
                Text(Self.heading)
                    .textCase(.uppercase)
                    .font(.paneFont(11.5, .semibold))
                    .tracking(0.575)
                    .foregroundStyle(.secondary)
                if let summary = Self.summary(sessions) {
                    Text(summary)
                        .font(.paneFont(11.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .padding(.horizontal, WorkspaceClipsPane.sidePadding)
            .frame(height: WorkspaceClipsPane.headerHeight)
            Rectangle().fill(Palette.line).frame(height: 1)
            if sessions.isEmpty {
                VStack(spacing: 6) {
                    Text(Self.emptyTitle).font(.paneFont(13, .semibold))
                    Text(Self.emptyText)
                        .font(.paneFont(12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let byName = Dictionary(clips.map { ($0.recording.name, $0) }, uniquingKeysWith: { first, _ in first })
                GeometryReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(sessions) { copy in
                                SessionRow(
                                    copy: copy, isSelected: copy.id == selected,
                                    clips: (copy.record?.sources ?? [copy.nameFacts.first]).compactMap { byName[$0] },
                                    appear: actions.appear, select: { select(copy) },
                                    play: actions.openSession, reveal: actions.revealSession)
                            }
                        }
                        .padding(.horizontal, WorkspaceClipsPane.sidePadding)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
                        .background(Color.clear.contentShape(Rectangle()).onTapGesture { clearSelection() })
                    }
                }
            }
        }
        .background(Palette.canvas)
    }

    static func labels(sessions: [SessionCopy], selected: SessionCopy.ID?, notice: RecorderModel.Notice?) -> [String] {
        var lines: [String] = []
        if let notice { lines.append("notice: \(notice.text)") }
        lines.append("header: \(heading)\(summary(sessions).map { " · \($0)" } ?? "")")
        if sessions.isEmpty { lines.append("empty: \(emptyTitle) / \(emptyText)") }
        for copy in sessions { lines += SessionRow.labels(copy, selected: copy.id == selected) }
        return lines
    }
}
