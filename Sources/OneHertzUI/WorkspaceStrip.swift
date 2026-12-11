import AppKit
import OneHertzCore
import SwiftUI

/// The capture controls, always in the window's header: Record (⌘R), Pause, the display's
/// name, the state and the recording's clock, today's total, and "Stats & Display", which
/// opens a popover (the live preview while recording, the display picker, the overview).
/// In a wide window it sits inside the toolbar's row (`isInline`); in a narrower one it is
/// a row of its own under the toolbar. The strip itself reads no value that changes every
/// second: the clock (`LiveClock`) and the popover's preview (`LivePreviewCard`) are the
/// leaves that call `live`.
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
    /// Reads a recording's live values; called only by the clock and the popover's preview.
    var live: (@MainActor () -> LiveCapture)? = nil
    var preview: CGImage? = nil
    /// Whether the popover is open. The panel keeps it, so a header that moves between one
    /// row and two keeps the popover's state.
    @Binding var showsDetails: Bool
    /// Inside the toolbar's row: no padding or background of its own, and one arrangement.
    var isInline = false

    static let detailsTitle = "Stats & Display"
    static let detailsHelp = "Show the overview and choose the display"

    /// What the strip shows at a width, widest first. The display's name is cut with an ellipsis first
    /// (inside every arrangement, down to `nameIdealWidth`); then "Stats & Display" becomes
    /// its icon; then today's total goes (it is in the popover), then the display's name
    /// (also there). Record, Pause, the state and the clock never go.
    struct Arrangement: Equatable {
        var detailsAreLabelled = true
        var showsToday = true
        var showsName = true

        static let ordered: [Arrangement] = [
            Arrangement(), Arrangement(detailsAreLabelled: false),
            Arrangement(detailsAreLabelled: false, showsToday: false),
            Arrangement(detailsAreLabelled: false, showsToday: false, showsName: false),
        ]
        static var narrowest: Arrangement { ordered[ordered.count - 1] }
    }

    static let nameIdealWidth: CGFloat = 90

    var body: some View {
        if isInline {
            row(Arrangement())
        } else {
            ViewThatFits(in: .horizontal) {
                ForEach(Arrangement.ordered.indices, id: \.self) { row(Arrangement.ordered[$0]) }
            }
            .padding(.horizontal, 14)
            .frame(maxHeight: .infinity)
        }
    }

    /// The popover's content: the preview while there is a recording, then the display and
    /// the overview. The preview exists, and reads, only while the popover is open.
    private var details: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if Self.showsPreview(state) { LivePreviewCard(state: state, preview: preview, live: live) }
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
                .buttonStyle(RecordButtonStyle(isRecording: state.isRecording, height: .regular, fills: false))
                .fixedSize()
                .disabled(!state.canToggle)
                .help(state.recordHelp)
            if state.offersPause { PauseButton(state: state, height: .regular, isCompact: true, action: actions.togglePause) }
            HStack(spacing: 5) {
                if arrangement.showsName {
                    Text(Self.displayName(state))
                        .font(.paneFont(11.5, .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(idealWidth: Self.nameIdealWidth)
                }
                Group {
                    if let status = Self.statusText(state) {
                        if arrangement.showsName { Text("·").opacity(0.5) }
                        Text(status).foregroundStyle(state.isPaused ? Color.orange : state.isRecording ? Color.red : .secondary)
                        if Self.showsClock(state) { LiveClock(state: state, live: live) }
                    }
                    if arrangement.showsToday {
                        if arrangement.showsName || Self.statusText(state) != nil { Text("·").opacity(0.5) }
                        Text(Self.todayText(stats))
                    }
                }
                .font(.paneFont(11.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
            }
            .padding(.leading, 4)
            if !isInline { Spacer(minLength: 8) }
            Button { showsDetails.toggle() } label: {
                // The toolbar's own look (the Finder button): the accent colour, a symbol and a label.
                ControlLabel(arrangement.detailsAreLabelled ? Self.detailsTitle : nil, symbol: "chart.bar.xaxis")
            }
            .buttonStyle(.control(
                .quiet, width: arrangement.detailsAreLabelled ? nil : ControlHeight.regular.points, isOn: showsDetails,
                tint: .accentColor, padding: 8))
            .fixedSize()
            // Anchored to the button itself, so the arrow points at it. Only the arrangement ViewThatFits
            // shows is in the view tree, and `showsDetails` lives in the strip, so a resize that swaps
            // arrangements keeps the state and the new button presents it.
            .popover(isPresented: $showsDetails, arrowEdge: .bottom) { details }
            .help(Self.detailsHelp)
            .accessibilityLabel(Self.detailsTitle)
        }
    }

    /// The deeper blue of the design's "Stats & Display".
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

    /// The clock runs with a recording: while recording, paused or saving.
    static func showsClock(_ state: CaptureState) -> Bool {
        state.isRecording || state.phase == .saving
    }

    /// The popover leads with the preview card while there is a recording to preview.
    static func showsPreview(_ state: CaptureState) -> Bool { state.phase != .ready }

    static func labels(state: CaptureState, stats: UsageStats, settings: MenuSettings, preview: Bool = false) -> [String] {
        var lines = [
            "button: \(state.recordTitle) (⌘R)\(state.canToggle ? "" : " (dimmed)"); help: \(state.recordHelp)"
        ]
        lines += PauseButton.labels(state: state)
        lines.append("display: \(displayName(state))")
        if let status = statusText(state) { lines.append("state: \(status)") }
        if showsClock(state) { lines.append("clock: \(Format.clock(state.elapsed))") }
        lines.append("today: \(todayText(stats))")
        lines.append("button: \(detailsTitle) (help: \(detailsHelp); opens a popover: \(showsPreview(state) ? "preview, " : "")display picker, overview; an app's row filters the clips)")
        if showsPreview(state) { lines += PreviewCard.labels(state: state, hasImage: preview).map { "  popover \($0)" } }
        return lines
    }
}

/// The recording's clock in the header. It alone reads the live values there, so the
/// model's once-a-second writes redraw this text and nothing around it; while the window
/// is not on screen it reads nothing.
struct LiveClock: View {
    let state: CaptureState
    let live: (@MainActor () -> LiveCapture)?
    @State private var windowShown = true

    var body: some View {
        let elapsed = (windowShown ? live?().elapsed : nil) ?? state.elapsed
        Text(Format.clock(elapsed))
            .monospacedDigit()
            .background(WindowVisibility { windowShown = $0 })
            .accessibilityLabel("Recorded \(Format.clock(elapsed))")
    }
}

/// The preview card at the head of the "Stats & Display" popover, reading the newest frame
/// itself. It is made only while the popover is open.
struct LivePreviewCard: View {
    let state: CaptureState
    let preview: CGImage?
    let live: (@MainActor () -> LiveCapture)?

    var body: some View {
        let now = live?()
        PreviewCard(state: now.map { state.with($0) } ?? state, image: now.map(\.preview) ?? preview)
    }
}
