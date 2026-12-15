import AppKit
import OneHertzCore
import SwiftUI

/// The window and the menu-bar menu. It reads the model and hands plain values to
/// `MenuPanel`, which a tool can also draw with made-up values.
package struct MenuView: View {
    private let model: RecorderModel
    private let host: MenuPanel.Host

    package init(model: RecorderModel = .shared, host: MenuPanel.Host = .menu) {
        self.model = model
        self.host = host
    }

    package var body: some View {
        panel
            .onAppear { model.refresh() }
            .background(WindowVisibility { [host] shown in model.setShown(host, shown) })
    }

    /// Nothing here reads the values that change every second of a recording: `live` and
    /// `livePicture` read them inside the views that show them, so this body, and with it
    /// the sorted clips, the day sections and the overview, is not redone every second.
    package var panel: MenuPanel {
        // Drawn again when the day turns, for "Today" and the overview.
        _ = model.listedDay
        return MenuPanel(
            capture: capture,
            live: { model.liveCapture },
            livePicture: { model.livePicture(for: $0) },
            notice: model.notice,
            recordings: model.recordings,
            details: { model.details(for: $0) },
            primary: model.primaryCopy,
            exporting: { model.exporting($0) },
            update: model.updateState,
            settings: settings,
            actions: actions,
            host: host,
            apps: model.appTotals)
    }

    /// The model's settings, with the overview open or closed as this host last left it.
    private var settings: MenuSettings {
        var settings = model.settings
        settings.showsOverview = host == .menu ? model.overviewOpenInMenu : model.overviewOpenInWindow
        return settings
    }

    private var capture: CaptureState { model.captureState }

    private var actions: MenuActions { .wired(to: model, host: host) }
}

extension RecorderModel {
    /// What the capture pane shows, as a plain value. The menu-bar panel and the workspace
    /// both read it here.
    var captureState: CaptureState {
        let phase: CaptureState.Phase =
            switch self.phase {
            case .idle: .ready
            case .starting: .starting
            case .recording: .recording
            case .paused: .paused
            case .stopping: .saving
            }
        return CaptureState(
            phase: phase,
            canToggle: self.phase != .starting && self.phase != .stopping && !updater.isRestarting,
            displays: displays, display: recordedDisplay)
    }
}

extension MenuActions {
    /// Every button wired to the model. The menu-bar panel and the workspace both call this,
    /// so the two cannot drift; each view uses the closures it has buttons for. `host` picks
    /// which of the two overview settings `setShowsOverview` keeps.
    @MainActor
    static func wired(to model: RecorderModel, host: MenuPanel.Host) -> MenuActions {
        var actions = MenuActions()
        actions.toggleRecording = { model.toggle() }
        actions.togglePause = { model.togglePause() }
        actions.makeSession = { model.makeSession($0) }
        actions.openSession = { model.openSession($0) }
        actions.revealSession = { model.revealSession($0) }
        actions.chooseDisplay = { model.chooseDisplay($0) }
        actions.play = { model.play($0, $1) }
        actions.make = { model.make($0, $1) }
        actions.reveal = { model.reveal($0) }
        actions.showInFinderToDelete = { model.showInFinderToDelete($0) }
        actions.copyPath = { model.copyPath($0) }
        actions.appear = { model.want($0) }
        actions.disappear = { model.unwant($0) }
        actions.wantContext = { model.wantContext($0) }
        actions.openFolder = { model.openFolder() }
        actions.openWindow = { model.showWindow() }
        actions.wantOverview = { model.readAppTotals() }
        actions.setShowsOverview = { open in
            if host == .menu { model.overviewOpenInMenu = open } else { model.overviewOpenInWindow = open }
        }
        actions.setShowsSidebar = { model.workspaceShowsSidebar = $0 }
        actions.setShowsInspector = { model.workspaceShowsInspector = $0 }
        actions.setFoldsShortClips = { model.workspaceFoldsShortClips = $0 }
        actions.setCollapsesEarlierDays = { model.workspaceCollapsesEarlierDays = $0 }
        actions.setShowsDayTimeline = { model.workspaceShowsTimeline = $0 }
        actions.setCollapsesLibrary = { model.workspaceCollapsesLibrary = $0 }
        actions.setCollapsesProjects = { model.workspaceCollapsesProjects = $0 }
        actions.setTitle = { model.setTitle($0, $1) }
        actions.setFavorite = { model.setFavorite($0, $1) }
        actions.setProject = { model.setProject($0, $1) }
        actions.newProject = { model.newProject(named: $0, colour: $1) }
        actions.renameProject = { model.renameProject($0, to: $1) }
        actions.recolourProject = { model.recolourProject($0, to: $1) }
        actions.removeProject = { model.removeProject($0) }
        actions.quit = { NSApplication.shared.terminate(nil) }
        actions.openScreenRecordingSettings = { model.openScreenRecordingSettings() }
        actions.dismissNotice = { model.dismissNotice() }
        actions.setPlaySpeed = { model.playSpeed = $0 }
        actions.setOpensAtLogin = { model.setOpensAtLogin($0) }
        actions.setChecksAutomatically = { model.releaseUpdater.checksAutomatically = $0 }
        actions.setAppearance = { model.appearance = $0 }
        actions.setLogsWindowTitles = { model.logsWindowTitles = $0 }
        actions.setShowsInDock = { model.setShowsInDock($0) }
        actions.showWelcome = { model.showWelcome() }
        actions.setShowsInMenuBar = { model.setShowsInMenuBar($0) }
        actions.setLayout = { model.clipLayout = $0 }
        actions.setSort = { model.clipSort = $0 }
        actions.update = model.updateActions
        return actions
    }
}

/// What the panel's buttons do. Every one does nothing unless set, so a tool can draw the
/// panel without playing, recording or opening anything.
package struct MenuActions {
    package var toggleRecording: @MainActor () -> Void = {}
    /// Pause a running recording, or go on with a paused one.
    package var togglePause: @MainActor () -> Void = {}
    package var chooseDisplay: @MainActor (UInt32) -> Void = { _ in }
    package var play: @MainActor (Recording, RecordingLibrary.Copy.Kind) -> Void = { _, _ in }
    /// Makes the copy of this kind without opening it, if there is none and none of this
    /// recording is being made. The workspace's Export.
    package var make: @MainActor (Recording, RecordingLibrary.Copy.Kind) -> Void = { _, _ in }
    /// Makes one video of several recordings and shows it in Finder.
    package var makeSession: @MainActor ([Recording]) -> Void = { _ in }
    /// Plays a made one-video file, and shows it in Finder.
    package var openSession: @MainActor (URL) -> Void = { _ in }
    package var revealSession: @MainActor (URL) -> Void = { _ in }
    package var reveal: @MainActor (Recording) -> Void = { _ in }
    /// Shows the recording's folder in Finder, selected, so the person can delete it there.
    /// OneHertz never deletes or moves a file itself.
    package var showInFinderToDelete: @MainActor (Recording) -> Void = { _ in }
    /// Puts the path of the recording's master on the pasteboard.
    package var copyPath: @MainActor (Recording) -> Void = { _ in }
    /// A clip came into view: its picture and context are read then, not for the whole library.
    package var appear: @MainActor (Recording) -> Void = { _ in }
    /// A clip went out of view: a picture it asked for and has not got yet can wait.
    package var disappear: @MainActor (Recording) -> Void = { _ in }
    /// A search is looking at this clip: its context line (never its picture) is read, so
    /// the search can match it. Asked for each clip while the search field is not empty.
    package var wantContext: @MainActor (Recording) -> Void = { _ in }
    package var openFolder: @MainActor () -> Void = {}
    /// Opens the same controls in a window that can be moved, resized and kept open.
    package var openWindow: @MainActor () -> Void = {}
    package var quit: @MainActor () -> Void = {}
    package var openScreenRecordingSettings: @MainActor () -> Void = {}
    package var dismissNotice: @MainActor () -> Void = {}
    package var setPlaySpeed: @MainActor (ShareExporter.Speed) -> Void = { _ in }
    package var setOpensAtLogin: @MainActor (Bool) -> Void = { _ in }
    package var setChecksAutomatically: @MainActor (Bool) -> Void = { _ in }
    package var setAppearance: @MainActor (AppearanceChoice) -> Void = { _ in }
    package var setLogsWindowTitles: @MainActor (Bool) -> Void = { _ in }
    package var setShowsInDock: @MainActor (Bool) -> Void = { _ in }
    package var showWelcome: @MainActor () -> Void = {}
    package var setShowsInMenuBar: @MainActor (Bool) -> Void = { _ in }
    package var setLayout: @MainActor (ClipLayout) -> Void = { _ in }
    package var setSort: @MainActor (ClipSort) -> Void = { _ in }
    /// The overview's details came into view: the per-app totals are read then.
    package var wantOverview: @MainActor () -> Void = {}
    /// Opens or closes the overview's details above the clips.
    package var setShowsOverview: @MainActor (Bool) -> Void = { _ in }
    /// The workspace's sidebar and inspector shown or hidden (kept between launches).
    package var setShowsSidebar: @MainActor (Bool) -> Void = { _ in }
    package var setShowsInspector: @MainActor (Bool) -> Void = { _ in }
    /// The window's View menu (kept between launches).
    package var setFoldsShortClips: @MainActor (Bool) -> Void = { _ in }
    package var setCollapsesEarlierDays: @MainActor (Bool) -> Void = { _ in }
    package var setShowsDayTimeline: @MainActor (Bool) -> Void = { _ in }
    /// The library panel's sections, open or put away (kept between launches).
    package var setCollapsesLibrary: @MainActor (Bool) -> Void = { _ in }
    package var setCollapsesProjects: @MainActor (Bool) -> Void = { _ in }
    /// The person's own title for a recording (nil: back to the automatic line), and whether
    /// these recordings are favorites. Each change is a new notes file in the recording's folder.
    package var setTitle: @MainActor (Recording, String?) -> Void = { _, _ in }
    package var setFavorite: @MainActor ([Recording], Bool) -> Void = { _, _ in }
    /// Puts recordings in a project (by its id) or in none; makes, renames, recolours and
    /// takes off a project. Each change is a new file; a removed project's clips are kept.
    package var setProject: @MainActor ([Recording], String?) -> Void = { _, _ in }
    package var newProject: @MainActor (String, ProjectList.Colour) -> String? = { _, _ in nil }
    package var renameProject: @MainActor (String, String) -> Void = { _, _ in }
    package var recolourProject: @MainActor (String, ProjectList.Colour) -> Void = { _, _ in }
    package var removeProject: @MainActor (String) -> Void = { _ in }
    package var update = UpdateActions()

    package init() {}
}

package struct UpdateActions {
    package var check: @MainActor () -> Void = {}
    package var restart: @MainActor () -> Void = {}
    /// Dev builds: opens the build log.
    package var showLog: (@MainActor () -> Void)?

    package init() {}
}

/// The whole window, in two panes: capturing on the left (or Preferences, behind the
/// gear), the clips on the right. Plain values and closures only.
package struct MenuPanel: View {
    package static let width: CGFloat = 584
    package static let height: CGFloat = 470
    static let captureWidth: CGFloat = 232

    /// Where the panel is shown. Under the menu-bar item it has one size and a button that
    /// opens the window; in the window it is at least that size and grows with the window.
    package enum Host: Sendable {
        case menu, window
    }

    let capture: CaptureState
    let preview: CGImage?
    /// Reads a recording's live values (`LiveCapture`); called only by the capture pane.
    let live: (@MainActor () -> LiveCapture)?
    /// Reads the live preview of a recording in progress; called only by its picture.
    let livePicture: (@MainActor (Recording) -> CGImage?)?
    let notice: RecorderModel.Notice?
    let recordings: [Recording]
    let details: (Recording) -> ClipDetails
    let primary: RecordingLibrary.Copy.Kind
    let exporting: (Recording) -> (kind: RecordingLibrary.Copy.Kind, fraction: Double)?
    let update: UpdateState?
    let settings: MenuSettings
    let actions: MenuActions
    /// A clip to draw as if the pointer were over it.
    let hovered: Recording.ID?
    /// Where the left pane starts: a tool can draw Preferences.
    let startsInPreferences: Bool
    let host: Host
    /// Per-app time across the library, for the overview; nil until read.
    let apps: [SessionContext.App]?
    /// The moment "today" is counted from, and the calendar: a tool can fix both.
    let now: Date
    let calendar: Calendar
    @State private var showsPreferences: Bool

    package init(
        capture: CaptureState,
        preview: CGImage? = nil,
        live: (@MainActor () -> LiveCapture)? = nil,
        livePicture: (@MainActor (Recording) -> CGImage?)? = nil,
        notice: RecorderModel.Notice? = nil,
        recordings: [Recording],
        details: @escaping (Recording) -> ClipDetails = { _ in ClipDetails() },
        primary: RecordingLibrary.Copy.Kind = .standard,
        exporting: @escaping (Recording) -> (kind: RecordingLibrary.Copy.Kind, fraction: Double)? = { _ in nil },
        update: UpdateState?,
        settings: MenuSettings,
        actions: MenuActions = MenuActions(),
        hovered: Recording.ID? = nil,
        showsPreferences: Bool = false,
        host: Host = .menu,
        apps: [SessionContext.App]? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        self.host = host
        self.apps = apps
        self.now = now
        self.calendar = calendar
        self.capture = capture
        self.preview = preview
        self.live = live
        self.livePicture = livePicture
        self.notice = notice
        self.recordings = recordings
        self.details = details
        self.primary = primary
        self.exporting = exporting
        self.update = update
        self.settings = settings
        self.actions = actions
        self.hovered = hovered
        startsInPreferences = showsPreferences
        _showsPreferences = State(initialValue: showsPreferences)
    }

    package var body: some View {
        HStack(spacing: 0) {
            Group {
                if showsPreferences {
                    PreferencesPane(update: update, settings: settings, actions: actions) { showsPreferences = false }
                } else {
                    LiveCapturePane(
                        state: capture, preview: preview, live: live, update: update, settings: settings,
                        actions: actions, opensWindow: host == .menu
                    ) { showsPreferences = true }
                }
            }
            .padding(14)
            .frame(width: Self.captureWidth)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Palette.pane)
            Rectangle().fill(Palette.line).frame(width: 1)
            ClipsPane(
                notice: notice, sections: sections, layout: settings.layout, sort: settings.sort, speed: settings.playSpeed, actions: actions,
                hovered: hovered, summary: recordings.isEmpty ? nil : summary,
                overview: (stats, apps, calendar), showsOverview: settings.showsOverview)
        }
        .frame(
            minWidth: Self.width, idealWidth: Self.width, maxWidth: host == .menu ? Self.width : .infinity,
            minHeight: Self.height, idealHeight: Self.height, maxHeight: host == .menu ? Self.height : .infinity)
        // The menu-bar panel (MenuBarExtra, window style) is clear glass on macOS 27: without
        // a fill of its own, whatever is behind it shows through the panel and its text, about
        // half in light mode and nearly all in dark. `containerBackground(for: .window)` does
        // not reach that panel. The panel's own mask keeps the rounded corners. Measured in
        // research/2026-12-01/menu-panel-opacity.
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var clips: [Clip] {
        Clip.list(recordings, sort: settings.sort, details: details, exporting: exporting, primary: primary, livePicture: livePicture)
    }

    /// The clips under their day headings, or as one flat list when sorted by length or size.
    package var sections: [ClipSection] {
        ClipSection.sections(clips, sort: settings.sort, now: now, calendar: calendar)
    }

    package var stats: UsageStats { UsageStats(recordings: recordings, now: now, calendar: calendar) }

    /// "9 clips · 1.05 GB": how many, and the masters' total size.
    package var summary: String {
        let count = recordings.count == 1 ? "1 clip" : "\(recordings.count) clips"
        return "\(count) · \(Format.size(recordings.reduce(0) { $0 + $1.bytes }))"
    }

    /// Everything a person would read in the panel, for a tool that checks it without a screen.
    package var labels: [String] {
        var lines = ["== left pane"]
        lines += startsInPreferences
            ? PreferencesPane.labels(update: update, settings: settings)
            : CapturePane.labels(state: capture, update: update, settings: settings, preview: preview != nil, opensWindow: host == .menu)
        lines += ["== right pane", ClipsPane.headerLabel(layout: settings.layout, sort: settings.sort, speed: settings.playSpeed, summary: recordings.isEmpty ? nil : summary)]
        if let notice { lines += ["notice: \(notice.text)"] }
        if recordings.isEmpty { return lines + ClipsPane.emptyLabels }
        lines += OverviewStrip.labels(stats: stats, apps: apps, calendar: calendar, isOpen: settings.showsOverview)
        for section in sections { lines += section.labels }
        return lines
    }
}

/// The right pane: the clips header (grid or list, sort, Finder), a notice when there is
/// one, then the overview strip and the clips under their day headings, in one scroll.
struct ClipsPane: View {
    let notice: RecorderModel.Notice?
    let sections: [ClipSection]
    let layout: ClipLayout
    let sort: ClipSort
    /// The share-copy speed a click plays and an export makes.
    let speed: ShareExporter.Speed
    let actions: MenuActions
    let hovered: Recording.ID?
    let summary: String?
    /// The numbers for the strip above the clips.
    let overview: (stats: UsageStats, apps: [SessionContext.App]?, calendar: Calendar)
    let showsOverview: Bool
    /// The days whose short clips the person has opened out.
    @State private var unfolded: Set<Date> = []

    static let sortHelp = "Sort the clips"
    static let overviewHelp = "Overview: time of day and the apps in front"

    static let title = "Clips"
    static let cardMinimum: CGFloat = 150
    static let cardMaximum: CGFloat = 240
    static let finderTitle = "Finder"
    static let finderHelp = "Open the recordings folder in Finder"

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 12)
                .frame(height: 40)
            Rectangle().fill(Palette.line).frame(height: 1)
            if let notice {
                NoticeCard(notice: notice, actions: actions)
                    .padding([.horizontal, .top], 10)
            }
            if sections.isEmpty {
                empty
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        OverviewStrip(
                            stats: overview.stats, apps: overview.apps, calendar: overview.calendar, isOpen: showsOverview,
                            toggle: { actions.setShowsOverview(!showsOverview) }, want: actions.wantOverview)
                        ForEach(sections) { section in
                            SectionHeading(section: section)
                            clips(in: section)
                        }
                    }
                    .padding(10)
                }
                .scrollIndicators(.automatic)
            }
        }
    }

    @ViewBuilder
    private func clips(in section: ClipSection) -> some View {
        let isUnfolded = section.day.map(unfolded.contains) ?? false
        let shown = section.shown(unfolded: isUnfolded)
        let grouped = section.day != nil
        VStack(spacing: layout == .grid ? 8 : 2) {
            // The fold's row stays first, shut or open, so it also folds the clips away again.
            if !section.folded.isEmpty {
                FoldRow(section: section, isUnfolded: isUnfolded) {
                    guard let day = section.day else { return }
                    unfolded = isUnfolded ? unfolded.subtracting([day]) : unfolded.union([day])
                }
            }
            switch layout {
            case .grid:
                // Two columns at the panel's own width, more as the window widens.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.cardMinimum, maximum: Self.cardMaximum), spacing: 8, alignment: .top)], alignment: .leading, spacing: 8) {
                    ForEach(shown, id: \.recording.id) { clip in
                        ClipCard(clip: clip, actions: actions(for: clip), grouped: grouped, hovering: clip.recording.id == hovered)
                    }
                }
            case .list:
                LazyVStack(spacing: 2) {
                    ForEach(shown, id: \.recording.id) { clip in
                        ClipRow(clip: clip, actions: actions(for: clip), grouped: grouped, hovering: clip.recording.id == hovered)
                    }
                }
            }
        }
    }

    private func actions(for clip: Clip) -> ClipActions {
        let recording = clip.recording
        return ClipActions(
            play: { actions.play(recording, $0) }, reveal: { actions.reveal(recording) }, appear: { actions.appear(recording) })
    }

    static func speedLabel(_ speed: ShareExporter.Speed) -> String { "Play at \(WorkspaceText.speedName(speed))" }
    static let speedHelp = "How fast the copies play and export: an hour plays in"

    /// The speed menu: "Play at 60×", or "60×" when the header has no room for the words.
    private func speedMenu(short: Bool) -> some View {
        Menu {
            Picker(MenuSettings.speedTitle, selection: Binding(get: { speed }, set: { actions.setPlaySpeed($0) })) {
                ForEach(ShareExporter.Speed.allCases, id: \.self) { Text(MenuSettings.title(for: $0)).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            MenuFace(kind: .bare, tint: speed == .x60 ? .secondary : Palette.length, padding: 6) {
                Text(short ? WorkspaceText.speedName(speed) : Self.speedLabel(speed)).monospacedDigit()
            }
            .accessibilityLabel(Self.speedLabel(speed))
        }
        .controlMenu()
        .fixedSize()
        .help("\(Self.speedHelp) \(MenuSettings.hourPlays(at: speed))")
    }

    /// The header, in the widest arrangement that fits. The count and size are always there:
    /// first the speed's words go ("Play at 60×" becomes "60×"), then Finder's, then the
    /// "CLIPS" title (the summary reads as the title), and last the summary itself shortens
    /// ("128 · 12.34 GB"). Nothing is squeezed.
    private var header: some View {
        // The fixed controls (and ⌘I) are made once; only what is around them steps down.
        let controls = HStack(spacing: 4) {
            Button {
                actions.setShowsOverview(!showsOverview)
            } label: {
                Image(systemName: "chart.bar.xaxis")
            }
            .buttonStyle(.controlIcon(.bare, isOn: showsOverview, tint: showsOverview ? Palette.length : nil))
            .keyboardShortcut("i", modifiers: .command)
            .help(showsOverview ? OverviewStrip.closeHelp : Self.overviewHelp)
            .accessibilityLabel(OverviewStrip.title)
            .accessibilityAddTraits(showsOverview ? .isSelected : [])
            LayoutSwitch(layout: layout, choose: actions.setLayout)
            Menu {
                Picker(Self.sortHelp, selection: Binding(get: { sort }, set: { actions.setSort($0) })) {
                    ForEach(ClipSort.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                MenuFace(
                    kind: .bare, width: ControlHeight.regular.points, tint: sort == .newest ? .secondary : Palette.length,
                    showsChevron: false
                ) {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .accessibilityLabel(Self.sortHelp)
            }
            .controlMenu()
            .fixedSize()
            .help("\(Self.sortHelp): \(sort.title)")
        }
        return ViewThatFits(in: .horizontal) {
            headerRow(controls, title: true, shortSpeed: false, finderWords: true, shortSummary: false)
            headerRow(controls, title: true, shortSpeed: true, finderWords: true, shortSummary: false)
            headerRow(controls, title: true, shortSpeed: true, finderWords: false, shortSummary: false)
            headerRow(controls, title: false, shortSpeed: true, finderWords: false, shortSummary: false)
            headerRow(controls, title: false, shortSpeed: true, finderWords: false, shortSummary: true)
        }
    }

    private func headerRow<Controls: View>(
        _ controls: Controls, title: Bool, shortSpeed: Bool, finderWords: Bool, shortSummary: Bool
    ) -> some View {
        HStack(spacing: 6) {
            if title {
                Text(Self.title)
                    .textCase(.uppercase)
                    .font(.subheadline.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            controls
            speedMenu(short: shortSpeed)
            if let summary {
                Text(shortSummary ? Self.shortened(summary) : summary)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(title ? .tertiary : .secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            Spacer(minLength: 4)
            Button {
                actions.openFolder()
            } label: {
                Label(Self.finderTitle, systemImage: "folder")
                    .labelStyle(FinderLabelStyle(showsTitle: finderWords))
            }
            .buttonStyle(.borderless)
            .font(.callout.weight(.medium))
            // Quiet, like the controls beside it: in this header blue says a setting is not
            // at its usual value (the sort, the speed, the overview open), and Finder is none.
            .foregroundStyle(.secondary)
            .help(Self.finderHelp)
        }
    }

    /// "128 clips · 12.34 GB" as "128 · 12.34 GB", the last step before anything is cut.
    static func shortened(_ summary: String) -> String {
        summary.replacingOccurrences(of: " clips", with: "").replacingOccurrences(of: " clip", with: "")
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: "film.stack")
                .font(.title)
                .foregroundStyle(.tertiary)
            Text(Self.emptyTitle).font(.headline)
            Text(Self.emptyText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    static let emptyTitle = "No clips yet"
    static let emptyText = "Press Record. Each recording shows up here, with a picture and the apps you used."
    static var emptyLabels: [String] { ["empty: \(emptyTitle) / \(emptyText)"] }

    static func headerLabel(layout: ClipLayout, sort: ClipSort = .newest, speed: ShareExporter.Speed = .x60, summary: String?) -> String {
        "header: \(title.uppercased()); button: Overview (⌘I, help: \(overviewHelp)); [\(layout == .grid ? "grid" : "list")] sort menu: \(ClipSort.allCases.map { $0 == sort ? "[\($0.title)]" : $0.title }.joined(separator: ", ")); speed menu: \(ShareExporter.Speed.allCases.map { $0 == speed ? "[\(WorkspaceText.speedName($0))]" : WorkspaceText.speedName($0) }.joined(separator: ", ")) (\(Self.speedLabel(speed))); \(summary ?? ""); button: \(finderTitle) (help: \(finderHelp))"
    }
}

/// Grid or list, as two icons on a small track: the look every segmented control follows.
struct LayoutSwitch: View {
    let layout: ClipLayout
    let choose: @MainActor (ClipLayout) -> Void

    var body: some View {
        SegmentedControl(
            title: "Layout",
            items: [
                .init(value: ClipLayout.grid, symbol: "square.grid.2x2", help: "Show clips as a grid"),
                .init(value: ClipLayout.list, symbol: "list.bullet", help: "Show clips as a list"),
            ],
            selection: layout, choose: choose)
    }
}

struct NoticeCard: View {
    let notice: RecorderModel.Notice
    let actions: MenuActions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(notice.text)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            .font(.callout)
            HStack {
                if notice.needsPermission {
                    Button("Open Settings") { actions.openScreenRecordingSettings() }
                    Button("Quit OneHertz") { actions.quit() }
                }
                Button("Dismiss") { actions.dismissNotice() }
            }
            .controlSize(.small)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.orange.opacity(0.12)))
    }
}

enum Format {
    /// 0:07, 12:34, 1:02:03
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let (hours, minutes, secs) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }

    static func size(_ bytes: Int) -> String {
        Int64(bytes).formatted(.byteCount(style: .file))
    }

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }

    /// "10:47 AM"
    static func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute())
    }

    /// How long something ran, at a glance: "16 s" under a minute, then "22 min", "1 h 5 min".
    static func length(_ seconds: TimeInterval) -> String {
        seconds < 59.5 ? "\(max(1, Int(seconds.rounded()))) s" : UsageStats.duration(seconds)
    }

    /// "Today", "Yesterday", "Wed, Dec 2", and the year when it is not this one.
    static func dayTitle(_ day: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let before = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: before) { return "Yesterday" }
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        if calendar.component(.year, from: day) != calendar.component(.year, from: now) { style = style.year() }
        style.timeZone = calendar.timeZone
        return day.formatted(style)
    }
}

/// Says whether the window it is in is on screen: shown and not fully covered, minimised,
/// on another Space or closed. The live preview is made only while one is.
struct WindowVisibility: NSViewRepresentable {
    let changed: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> Reporter {
        Reporter(changed: changed)
    }

    func updateNSView(_ view: Reporter, context: Context) {
        view.changed = changed
    }

    final class Reporter: NSView {
        var changed: @MainActor (Bool) -> Void
        private var observer: NSObjectProtocol?
        private var shown: Bool?

        init(changed: @escaping @MainActor (Bool) -> Void) {
            self.changed = changed
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            if let window {
                observer = NotificationCenter.default.addObserver(
                    forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.report() }
                }
            }
            report()
        }

        private func report() {
            let now = window.map { $0.occlusionState.contains(.visible) } ?? false
            guard now != shown else { return }
            shown = now
            changed(now)
        }
    }
}

/// The Finder button's label: the words and the icon, or the icon alone.
private struct FinderLabelStyle: LabelStyle {
    let showsTitle: Bool

    func makeBody(configuration: Configuration) -> some View {
        if showsTitle {
            Label(configuration)
        } else {
            configuration.icon
        }
    }
}
