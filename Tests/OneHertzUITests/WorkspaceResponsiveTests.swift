import AppKit
import Foundation
import SwiftUI
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// The workspace window's bars at their narrowest: each steps down in a fixed order, and
/// the narrowest step of the toolbar, the strip and the selection bar fits the centre
/// column's smallest width, with a clip card (its minimum and its padding) to spare.
@MainActor
@Suite struct WorkspaceResponsiveTests {
    private static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func clip(_ name: String = "made-up", export: (kind: RecordingLibrary.Copy.Kind, fraction: Double)? = nil) -> Clip {
        let summary = ScreenRecorder.Summary(frames: 600, repeatedFrames: 0, droppedFrames: 0, seconds: 600, bytes: 1000)
        let recording = Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")), summary: summary, bytes: 5_100_000,
            isInProgress: false, playable: [], created: Self.start)
        return Clip(recording: recording, details: ClipDetails(context: "Notes · Draft"), export: export)
    }

    private func width<V: View>(_ view: V) -> CGFloat {
        let host = NSHostingView(rootView: view.fixedSize())
        return host.fittingSize.width
    }

    private struct ToolbarHost: View {
        @FocusState var focused: Bool
        let arrangement: WorkspaceToolbar.Arrangement
        var body: some View {
            WorkspaceToolbar(
                query: .constant(""), searchFocus: $focused, keys: WorkspaceKeys(), layout: WorkspaceLayout(), settings: MenuSettings(), summary: nil,
                actions: MenuActions())
                .row(arrangement)
                .environment(\.trafficLightInset, WorkspaceMetrics.trafficLightsWidth)
                .padding(.horizontal, 12)
        }
    }

    private func barWidth(_ arrangement: SelectionBar.Arrangement, _ clip: Clip) -> CGFloat {
        width(SelectionBar(clip: clip, speed: .x120, actions: MenuActions(), inspect: {}).row(arrangement))
    }

    private func severalWidth(_ arrangement: SelectionBar.Arrangement, session: SessionExport? = nil) -> CGFloat {
        let several = SeveralClips([clip("a"), clip("b"), clip("c")])
        return width(SeveralClipsBar(several: several, speed: .x120, session: session, actions: MenuActions(), inspect: {}).row(arrangement))
    }

    private func stripWidth(_ arrangement: WorkspaceStrip.Arrangement, phase: CaptureState.Phase = .saving) -> CGFloat {
        let strip = WorkspaceStrip(
            state: CaptureState(phase: phase, elapsed: 36_000), stats: UsageStats(recordings: []), apps: nil, calendar: .current,
            settings: MenuSettings(), actions: MenuActions(), showsDetails: .constant(false))
        return width(strip.row(arrangement).padding(.horizontal, 14))
    }

    private struct OneRowHost: View {
        @FocusState var focused: Bool
        let state: CaptureState
        var body: some View {
            var stats = UsageStats(recordings: [])
            stats.todaySeconds = 11 * 3600 + 59 * 60
            return WorkspaceToolbar(
                query: .constant(""), searchFocus: $focused, keys: WorkspaceKeys(), layout: WorkspaceLayout(),
                settings: MenuSettings(sort: .longest), summary: nil, actions: MenuActions(),
                capture: WorkspaceStrip(
                    state: state, stats: stats, apps: nil, calendar: .current, settings: MenuSettings(), actions: MenuActions(),
                    showsDetails: .constant(false), isInline: true))
                .row(WorkspaceToolbar.Arrangement())
                .environment(\.trafficLightInset, WorkspaceMetrics.trafficLightsWidth)
                .padding(.horizontal, 12)
        }
    }

    /// The header's one row is chosen by a fixed width, so it has to hold the widest state:
    /// every word shown, a recording hours long, paused or saving, a long display name at
    /// the width the name is cut to.
    @Test func theCaptureControlsFitTheToolbarFromTheOneRowWidth() {
        let display = DisplayChoice(id: 1, name: "A Made-up Display With A Very Long Name")
        var widest: CGFloat = 0
        for phase in [CaptureState.Phase.ready, .starting, .recording, .paused, .saving] {
            let state = CaptureState(phase: phase, elapsed: 36_000 + 59 * 60 + 59, display: display)
            let needed = width(OneRowHost(state: state))
            widest = max(widest, needed)
            #expect(needed <= WorkspaceMetrics.oneRowHeaderWidth, "\(phase) needs \(needed)")
        }
        // Not far over either: the two-row header costs a row of the window's height.
        #expect(widest >= WorkspaceMetrics.oneRowHeaderWidth - 120, "widest \(widest)")
    }

    @Test func eachStepDropsSomethingAndNothingComesBack() {
        func flags(_ a: SelectionBar.Arrangement) -> [Bool] { [!a.showsMetadata, a.speedIsMenu, a.inspectIsIcon, a.exportIsIcon] }
        let bar = SelectionBar.Arrangement.ordered.map(flags)
        for (wide, narrow) in zip(bar, bar.dropFirst()) {
            #expect(zip(wide, narrow).allSatisfy { !$0 || $1 }, "a step brought a control back")
            #expect(wide != narrow)
        }
        #expect(bar.first == [false, false, false, false] && bar.last == [true, true, true, true])
        let toolbar = WorkspaceToolbar.Arrangement.ordered
        #expect(toolbar.first == WorkspaceToolbar.Arrangement() && toolbar.count == 3)
        #expect(toolbar.last?.showsTitle == false && toolbar[1].showsTitle && !toolbar[1].showsLabels)
        let strip = WorkspaceStrip.Arrangement.ordered
        #expect(strip.map(\.detailsAreLabelled) == [true, false, false, false])
        #expect(strip.map(\.showsToday) == [true, true, false, false] && strip.map(\.showsName) == [true, true, true, false])
    }

    @Test func eachStepIsNarrowerThanTheLast() {
        let c = clip()
        let bar = SelectionBar.Arrangement.ordered.map { barWidth($0, c) }
        #expect(zip(bar, bar.dropFirst()).allSatisfy { $0 > $1 }, "\(bar)")
        let toolbar = WorkspaceToolbar.Arrangement.ordered.map { width(ToolbarHost(arrangement: $0)) }
        #expect(zip(toolbar, toolbar.dropFirst()).allSatisfy { $0 > $1 }, "\(toolbar)")
        let strip = WorkspaceStrip.Arrangement.ordered.map { stripWidth($0) }
        #expect(zip(strip, strip.dropFirst()).allSatisfy { $0 > $1 }, "\(strip)")
    }

    @Test func theNarrowestStepsFitTheCentreColumnsSmallestWidth() {
        let room = WorkspaceMetrics.centreMinimumWidth
        let c = clip()
        let bar = barWidth(.narrowest, c)
        let toolbar = width(ToolbarHost(arrangement: .narrowest))
        // The capture row is in every window now, so every state has to fit, the widest
        // being a recording (Stop Capture, Pause, the state and an hours-long clock).
        let strip = [CaptureState.Phase.ready, .starting, .recording, .paused, .saving].map { stripWidth(.narrowest, phase: $0) }.max() ?? 0
        // The bar's count includes a title column at its smallest, 96 pt.
        #expect(bar + 16 <= room, "bar \(bar) of \(room)")
        #expect(toolbar + 16 <= room, "toolbar \(toolbar) of \(room)")
        #expect(strip + 16 <= room, "strip \(strip) of \(room)")
        // The bar for several clips steps down the same way and fits too, its button
        // reading the progress included.
        let several = SelectionBar.Arrangement.ordered.map { severalWidth($0) }
        #expect(zip(several, several.dropFirst()).allSatisfy { $0 > $1 }, "\(several)")
        #expect(severalWidth(.narrowest) + 16 <= room, "several \(several)")
        let making = SessionExport(recordings: ["/made-up/a", "/made-up/b", "/made-up/c"], fraction: 1)
        #expect(severalWidth(.narrowest, session: making) + 16 <= room)
        // Every column shown, window at its minimum: the centre is a full card wide.
        let card = WorkspaceMetrics.cardMinimumWidth + 32
        #expect(WorkspaceMetrics.everyColumnWidth - WorkspaceMetrics.sidebarWidth - WorkspaceMetrics.inspectorWidth >= card)
    }
}
