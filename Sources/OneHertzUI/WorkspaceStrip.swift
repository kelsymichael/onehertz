import AppKit
import OneHertzCore
import SwiftUI

/// The compact strip under the toolbar while the sidebar is hidden: Record (⌘R), the display's
/// name, today's total, and "Stats & Display", which opens a popover. It shows no value that
/// changes every second, so it takes plain values: while recording it names the state
/// ("Recording") but has no clock, because the panel gives it no `live` closure.
struct WorkspaceStrip: View {
    let state: CaptureState
    let stats: UsageStats
    let apps: [SessionContext.App]?
    let calendar: Calendar
    let settings: MenuSettings
    let actions: MenuActions
    /// The app the clips are filtered by, and how an app's row in the popover sets the filter.
    var filteredApp: Set<String> = []
    var setFilter: ((String) -> Void)? = nil

    @State private var showsDetails = false

    static let detailsTitle = "Stats & Display"
    static let detailsHelp = "Show the overview and choose the display"

    /// What the strip shows at a width, widest first. The display's name is cut with an ellipsis first
    /// (inside every arrangement, down to `nameIdealWidth`); then "Stats & Display" becomes
    /// its icon. Record never shrinks.
    struct Arrangement: Equatable {
        var detailsAreLabelled = true

        static let ordered: [Arrangement] = [Arrangement(), Arrangement(detailsAreLabelled: false)]
        static var narrowest: Arrangement { ordered[ordered.count - 1] }
    }

    static let nameIdealWidth: CGFloat = 90

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Arrangement.ordered.indices, id: \.self) { row(Arrangement.ordered[$0]) }
        }
        .padding(.horizontal, 14)
        .frame(maxHeight: .infinity)
        .background(Palette.strip)
    }

    /// The popover's content, unchanged.
    private var details: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                DisplayButton(state: state, choose: actions.chooseDisplay)
                OverviewDetails(
                    stats: stats, apps: apps, calendar: calendar, style: .sidebar, filteredApp: filteredApp,
                    setFilter: setFilter)
            }
            .padding(14)
            .onAppear { actions.wantOverview() }
        }
        .frame(width: 258)
        .frame(maxHeight: 560)
    }

    func row(_ arrangement: Arrangement) -> some View {
        HStack(spacing: 8) {
            Button(state.recordTitle) { actions.toggleRecording() }
                .buttonStyle(StripRecordStyle(isRecording: state.isRecording))
                .fixedSize()
                .disabled(!state.canToggle)
                .help(state.recordHelp)
            if state.offersPause { PauseButton(state: state, height: 28, isCompact: true, action: actions.togglePause) }
            HStack(spacing: 5) {
                Text(Self.displayName(state))
                    .font(.paneFont(11.5, .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(idealWidth: Self.nameIdealWidth)
                Group {
                    if let status = Self.statusText(state) {
                        Text("·").opacity(0.5)
                        Text(status).foregroundStyle(state.isPaused ? Color.orange : state.isRecording ? Color.red : .secondary)
                    }
                    Text("·").opacity(0.5)
                    Text(Self.todayText(stats))
                }
                .font(.paneFont(11.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
            }
            .padding(.leading, 4)
            Spacer(minLength: 8)
            Button { showsDetails.toggle() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chart.bar").font(.paneFont(12))
                    if arrangement.detailsAreLabelled { Text(Self.detailsTitle).font(.paneFont(11, .medium)).lineLimit(1) }
                }
                .foregroundStyle(Self.link)
                .padding(.horizontal, arrangement.detailsAreLabelled ? 8 : 0)
                .frame(minWidth: arrangement.detailsAreLabelled ? 0 : 28, minHeight: 25)
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(showsDetails ? WorkspaceToolbar.activeFill : WorkspaceToolbar.fieldFill))
                .fixedSize()
            }
            .buttonStyle(.plain)
            // Anchored to the button itself, so the arrow points at it. Only the arrangement ViewThatFits
            // shows is in the view tree, and `showsDetails` lives in the strip, so a resize that swaps
            // arrangements keeps the state and the new button presents it.
            .popover(isPresented: $showsDetails, arrowEdge: .bottom) { details }
            .help(Self.detailsHelp)
            .accessibilityLabel(Self.detailsTitle)
        }
    }

    /// The deeper blue of the design's "Stats & Display".
    private static let link = Palette.adaptive(
        light: NSColor(srgbRed: 0.212, green: 0.384, blue: 0.89, alpha: 1),
        dark: NSColor(srgbRed: 0.45, green: 0.62, blue: 1, alpha: 1))

    static func displayName(_ state: CaptureState) -> String { state.display?.name ?? "Main display" }

    /// "Recording", "Saving…" and so on while not at rest; nil when ready.
    static func statusText(_ state: CaptureState) -> String? { state.phase == .ready ? nil : state.status }

    /// "47m today", "1h 5m today", "2h today".
    static func todayText(_ stats: UsageStats) -> String {
        let minutes = Int((max(0, stats.todaySeconds.isFinite ? stats.todaySeconds : 0) / 60).rounded())
        let (hours, rest) = (minutes / 60, minutes % 60)
        let total = hours > 0 ? (rest > 0 ? "\(hours)h \(rest)m" : "\(hours)h") : "\(rest)m"
        return "\(total) today"
    }

    static func labels(state: CaptureState, stats: UsageStats, settings: MenuSettings) -> [String] {
        var lines = [
            "button: \(state.recordTitle) (⌘R)\(state.canToggle ? "" : " (dimmed)"); help: \(state.recordHelp)"
        ]
        lines += PauseButton.labels(state: state)
        lines.append("display: \(displayName(state))")
        if let status = statusText(state) { lines.append("state: \(status)") }
        lines.append("today: \(todayText(stats))")
        lines.append("button: \(detailsTitle) (help: \(detailsHelp); opens a popover: display picker, overview; an app's row filters the clips)")
        return lines
    }
}

/// Record / Stop Capture at the strip's height: the same look as `RecordButtonStyle`, 28 pt tall.
private struct StripRecordStyle: ButtonStyle {
    let isRecording: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            if isRecording {
                RoundedRectangle(cornerRadius: 2, style: .continuous).fill(.white).frame(width: 8, height: 8)
            } else {
                Circle().fill(.red).frame(width: 8, height: 8)
            }
            configuration.label
        }
        .font(.paneFont(12, .semibold))
        .foregroundStyle(isRecording ? Color.white : Palette.onPrimary)
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isRecording ? Color.red : Color.primary))
        .opacity(configuration.isPressed ? 0.8 : isEnabled ? 1 : 0.45)
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

