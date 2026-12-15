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
    /// What a press of "Stats & Display" does; it keeps when the popover last went away by itself.
    @State private var toggle = DetailsToggle()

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

    /// The popover's content. It exists, and its preview reads, only while the popover is open.
    private var details: some View {
        CaptureDetails(
            state: state, stats: stats, apps: apps, calendar: calendar, actions: actions, filteredApp: filteredApp,
            setFilter: setFilter, live: live, preview: preview)
            // The whole popover, its arrow included, is the content's solid ground.
            .presentationBackground(CaptureDetails.ground)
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
            Button { showsDetails = toggle.pressed(isShown: showsDetails) } label: {
                // The toolbar's own look (the Finder button): a symbol and a label in the text colour.
                ControlLabel(arrangement.detailsAreLabelled ? Self.detailsTitle : nil, symbol: "chart.bar.xaxis")
            }
            .buttonStyle(.control(
                .quiet, width: arrangement.detailsAreLabelled ? nil : ControlHeight.regular.points, isOn: showsDetails,
                padding: 8))
            .fixedSize()
            // Anchored to the button itself, so the arrow points at it. Only the arrangement ViewThatFits
            // shows is in the view tree, and `showsDetails` lives in the strip, so a resize that swaps
            // arrangements keeps the state and the new button presents it. The binding is the
            // panel's value with one thing added: the popover going away by itself is told to
            // `toggle`, so the press that sent it away does not open it again.
            .popover(
                isPresented: Binding(
                    get: { showsDetails },
                    set: { shows in
                        toggle.popoverIsSet(shows, wasShown: showsDetails)
                        showsDetails = shows
                    }),
                arrowEdge: .bottom
            ) { details }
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

/// What a press of "Stats & Display" does to its popover. A button that only turned the
/// value round could not close the popover with a click: macOS closes a popover as the
/// mouse goes down anywhere outside it, its own button included, and the button acts as
/// the mouse comes up, by when the popover was closed and the press opened it again (seen
/// in the running app with a real click, 2026-12-15; a press through accessibility has no
/// mouse going down and closed it). So the one press that follows the popover going away
/// by itself within `settles` opens nothing. A press held longer than that still opens it
/// again, and so does a second press, however soon.
@MainActor
final class DetailsToggle {
    /// Longer than a click takes from the mouse going down to its coming up.
    static let settles: TimeInterval = 0.5

    /// When the popover last went away by itself, in the system's uptime; nil once a press
    /// has answered for it. A plain value in a reference, not observed: writing it redraws
    /// nothing.
    private var dismissed: TimeInterval?

    init() {}

    /// The popover's own binding is being set. Showing and told to stop, it went away by
    /// itself (a click outside it, Escape inside it); the button's own press sets the
    /// panel's value and never comes this way while it shows.
    func popoverIsSet(_ shows: Bool, wasShown: Bool, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        if wasShown, !shows { dismissed = now }
    }

    /// Whether the popover shows after a press of the button.
    func pressed(isShown: Bool, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        defer { dismissed = nil }
        if isShown { return false }
        if let dismissed, now - dismissed < Self.settles { return false }
        return true
    }
}

/// What the "Stats & Display" popover holds: the preview while there is a recording, the
/// display, and the overview (figures, the last 14 days, time of day, the apps in front,
/// whose rows filter the clips).
///
/// It is numbers and charts, so it is content and its ground is solid, like the rest of
/// the window's content, in a tone of its own (`Palette.popover`): it opens over the day
/// surfaces, the cards and the list's rows, and with the inspector's fill it was a level
/// from a day's surface, its edge and its three tiles all but lost in the light
/// appearance. The rim and the shadow round it are the system's and are left alone: a
/// line of the app's own inside them doubled the rim and crossed the arrow's base (seen
/// in the running app, 2026-12-15). Left as the system's popover it was clear
/// glass on macOS 27: a clip's picture under it showed through the charts as a patch of its
/// colour, half the sections were on white cards and half straight on the glass, and at 258
/// by 560 pt the activity note and the last app's row were cut off (seen in the running
/// app, 2026-12-15). It is as tall as what it holds, up to `maximumHeight`, and scrolls
/// only past that. Its tallest state, a recording with six apps listed, is 757 pt (measured
/// in the `stats-popover-recording` scene), so the cap is over that: at 720 the last app's
/// row was cut again. Solid, so a tool can draw it: the `stats-popover*` scenes.
package struct CaptureDetails: View {
    let state: CaptureState
    let stats: UsageStats
    let apps: [SessionContext.App]?
    let calendar: Calendar
    let actions: MenuActions
    var filteredApp: Set<String> = []
    var setFilter: ((String) -> Void)? = nil
    var live: (@MainActor () -> LiveCapture)? = nil
    var preview: CGImage? = nil

    static let width: CGFloat = 300
    static let maximumHeight: CGFloat = 780
    static let padding: CGFloat = 16
    static let ground = Palette.popover

    package init(
        state: CaptureState, stats: UsageStats, apps: [SessionContext.App]?, calendar: Calendar, actions: MenuActions = MenuActions(),
        filteredApp: Set<String> = [], setFilter: ((String) -> Void)? = nil, live: (@MainActor () -> LiveCapture)? = nil,
        preview: CGImage? = nil
    ) {
        self.state = state
        self.stats = stats
        self.apps = apps
        self.calendar = calendar
        self.actions = actions
        self.filteredApp = filteredApp
        self.setFilter = setFilter
        self.live = live
        self.preview = preview
    }

    /// What a person reads in the popover, in order.
    package static func labels(
        state: CaptureState, stats: UsageStats, apps: [SessionContext.App]?, calendar: Calendar, preview: Bool = false,
        filteredApp: Set<String> = []
    ) -> [String] {
        var lines: [String] = []
        if WorkspaceStrip.showsPreview(state) { lines += PreviewCard.labels(state: state, hasImage: preview) }
        if state.choosesDisplay {
            lines.append("display picker (help: \(CaptureState.displayHelp)):")
            lines += state.displays.map { "  \($0.id == state.display?.id ? "✓" : " ") \($0.name)" }
        } else {
            lines.append("display: \(WorkspaceStrip.displayName(state))")
        }
        return lines + OverviewDetails.sidebarLabels(stats: stats, apps: apps, calendar: calendar, filters: true, filteredApp: filteredApp)
    }

    package var body: some View {
        // The popover keeps the height it opened at (seen, the cause not found). Opened
        // with the apps still being read it was 469 pt tall, and when they arrived it cut
        // them off after the first: in this scroll view, and just the same with the
        // content laid out plainly under a `ViewThatFits` (both in the running app,
        // 2026-12-15). So the apps arriving must not make it taller: `OverviewApps` holds
        // a full list's room while it reads (seen in the running app: the first open
        // after a launch 644 pt tall with all six apps). Two things can still outgrow an
        // open popover and are left to its scrolling: a list of under six apps that gains
        // one when the totals are read again, and a recording started while it is open,
        // which adds the preview.
        ScrollView { content }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: Self.width)
            .frame(maxHeight: Self.maximumHeight)
            .background(Self.ground)
            .onAppear { actions.wantOverview() }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            if WorkspaceStrip.showsPreview(state) { LivePreviewCard(state: state, preview: preview, live: live) }
            DisplayButton(state: state, choose: actions.chooseDisplay)
            Rectangle().fill(Palette.line).frame(height: 1)
            OverviewDetails(
                stats: stats, apps: apps, calendar: calendar, style: .sidebar, filteredApp: filteredApp,
                setFilter: setFilter)
        }
        .padding(Self.padding)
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
