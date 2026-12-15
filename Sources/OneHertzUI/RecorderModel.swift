import AppKit
import CoreGraphics
import Observation
import OneHertzCore
import ServiceManagement

/// Everything the menu and the window show and do. Lives on the main actor; the recorder
/// does its own work on its own queue.
@MainActor
@Observable
package final class RecorderModel {
    enum Phase: Equatable {
        case idle, starting, recording, paused, stopping
    }

    package struct Notice: Equatable {
        package var text: String
        /// True when the fix is to allow OneHertz to record the screen, then relaunch it.
        package var needsPermission = false

        package init(text: String, needsPermission: Bool = false) {
            self.text = text
            self.needsPermission = needsPermission
        }
    }

    package static let shared = RecorderModel()

    private(set) var phase = Phase.idle
    private(set) var session: ScreenRecorder.Session?
    private(set) var progress = ScreenRecorder.Progress()
    private(set) var bytes = 0
    private(set) var elapsed: TimeInterval = 0
    private(set) var notice: Notice?
    package private(set) var recordings: [Recording] = [] {
        didSet { recordingsByID = Dictionary(recordings.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
    }
    /// The person's projects, read by `refresh()` from the newest list file.
    package private(set) var projects = ProjectList(projects: [])
    /// Why the last change to notes or projects was not saved, for the window to say; nil when it was.
    package var notesFailure: String?
    /// The videos made of several recordings, newest first, read with the library by
    /// `refresh()` (one directory listing and a small JSON file each).
    package private(set) var sessions: [SessionCopy] = []
    /// The same recordings by id, so a queue never scans the list.
    @ObservationIgnored private var recordingsByID: [String: Recording] = [:]
    /// The displays that can be recorded, the main display (the one with the menu bar) first.
    private(set) var displays: [DisplayChoice] = []
    /// The display the person chose, kept between launches. Nil, or one that is not
    /// connected, records the main display.
    private(set) var chosenDisplayID: UInt32?
    /// The speed of the share copy a row's play button makes, kept between launches.
    var playSpeed = ShareExporter.Speed.x60 {
        didSet { defaults.set(playSpeed.rawValue, forKey: Keys.playSpeed) }
    }
    private(set) var loginItem = MenuSettings.LoginItem.unavailable
    /// Light, dark, or the system's, for this app's windows. Kept between launches.
    var appearance = AppearanceChoice.system {
        didSet {
            defaults.set(appearance.rawValue, forKey: Keys.appearance)
            applyAppearance()
        }
    }
    /// Whether new recordings log the front window's title with each frame. On unless the
    /// person turns it off; the titles stay in the recording's folder.
    var logsWindowTitles = true {
        didSet { defaults.set(logsWindowTitles, forKey: Keys.logsWindowTitles) }
    }
    /// Whether the app shows in the Dock, the menu bar or both. Kept between launches; the
    /// app applies it through `onPresenceChange`.
    package private(set) var presence = Presence() {
        didSet {
            guard presence != oldValue else { return }
            presence.save(to: defaults)
            onPresenceChange?()
        }
    }
    @ObservationIgnored package var onPresenceChange: (@MainActor () -> Void)?
    // Assign only a changed value: a mutation in place tells Observation the value changed
    // even when it did not, and `MenuBarExtra(isInserted:)` sets its binding on every
    // update, so the app's scene updated without end once a setting changed (the app hung
    // at 75 % CPU on the first click of "Show in Dock").
    package func setShowsInDock(_ on: Bool) {
        var next = presence
        next.setDock(on)
        if next != presence { presence = next }
    }

    package func setShowsInMenuBar(_ on: Bool) {
        var next = presence
        next.setMenuBar(on)
        if next != presence { presence = next }
    }
    /// Clips as a grid of pictures or a list. Kept between launches.
    var clipLayout = ClipLayout.grid {
        didSet { defaults.set(clipLayout.rawValue, forKey: Keys.clipLayout) }
    }
    /// The order of the clip list. Kept between launches.
    var clipSort = ClipSort.newest {
        didSet { defaults.set(clipSort.rawValue, forKey: Keys.clipSort) }
    }
    /// Whether the overview's details are open above the clips, in the menu-bar panel and
    /// in the window. Kept between launches; the small panel starts closed, the window too.
    var overviewOpenInMenu = false {
        didSet { defaults.set(overviewOpenInMenu, forKey: Keys.overviewOpenInMenu) }
    }
    var overviewOpenInWindow = false {
        didSet { defaults.set(overviewOpenInWindow, forKey: Keys.overviewOpenInWindow) }
    }
    /// Whether the workspace window shows its sidebar and its inspector. Kept between
    /// launches, with both shown at first. The selected clip is not kept.
    var workspaceShowsSidebar = true {
        didSet { defaults.set(workspaceShowsSidebar, forKey: Keys.workspaceShowsSidebar) }
    }
    var workspaceShowsInspector = true {
        didSet { defaults.set(workspaceShowsInspector, forKey: Keys.workspaceShowsInspector) }
    }
    /// The window's View menu, kept between launches: brief clips fold into one line, every
    /// day but the first folds into a row, an open day shows its timeline.
    var workspaceFoldsShortClips = true {
        didSet { defaults.set(workspaceFoldsShortClips, forKey: Keys.workspaceFoldsShortClips) }
    }
    var workspaceCollapsesEarlierDays = false {
        didSet { defaults.set(workspaceCollapsesEarlierDays, forKey: Keys.workspaceCollapsesEarlierDays) }
    }
    var workspaceShowsTimeline = true {
        didSet { defaults.set(workspaceShowsTimeline, forKey: Keys.workspaceShowsTimeline) }
    }
    /// The library panel's two sections, each open or put away, kept between launches.
    var workspaceCollapsesLibrary = false {
        didSet { defaults.set(workspaceCollapsesLibrary, forKey: Keys.workspaceCollapsesLibrary) }
    }
    var workspaceCollapsesProjects = false {
        didSet { defaults.set(workspaceCollapsesProjects, forKey: Keys.workspaceCollapsesProjects) }
    }
    /// A small picture of the newest captured frame while recording, a couple of seconds old
    /// at most. Nil at rest: the preview never keeps capture running.
    private(set) var livePreview: CGImage?
    /// Dev builds: rebuilds the local checkout.
    let updater = AppUpdater()
    /// Public builds: Sparkle updates from the release feed.
    let releaseUpdater = ReleaseUpdater()

    /// Called when something needs the user's attention while they may not be looking,
    /// such as a recording cut short. The app shows its window.
    package var onAttention: (@MainActor () -> Void)?

    private var recorder: ScreenRecorder?
    private var folder: SessionFolder?
    private var started: Date?
    /// The pauses of the recording in progress, so `elapsed` counts recorded time only.
    @ObservationIgnored private var pauses = PauseClock()
    /// The pause or resume in flight: the next one waits for it.
    @ObservationIgnored private var pauseStep: Task<Void, Never>?
    private var clock: Task<Void, Never>?
    /// Keeps App Nap from slowing the once-a-second tick while the window is closed.
    private var activity: NSObjectProtocol?
    /// The start or stop in flight. Quit waits for it.
    private var transition: Task<Void, Never>?
    @ObservationIgnored private var isResuming = false
    /// An interruption that arrived while the recording was still starting.
    private var pendingInterruption: String?
    /// Playback copies being made.
    private var exports: [ExportKey: Task<Void, Never>] = [:]
    /// How far each of them has got, 0 to 1. A re-timed copy takes milliseconds and never
    /// reports; a share copy decodes every frame and takes seconds.
    private var exportProgress: [ExportKey: Double] = [:]
    /// The one video being made of several recordings, if any.
    package private(set) var sessionExport: SessionExport?
    @ObservationIgnored private var sessionTask: Task<Void, Never>?
    /// The time away found in each closed recording, by its id. A closed master never changes.
    private var measuredAway: [String: TimeAway] = [:]
    private var isMeasuringAway = false
    /// What recordings that were never closed hold, read from their masters, by id and the
    /// master's size (one still growing is read again). In memory only: the library is read,
    /// never written.
    private var recovered: [String: (bytes: Int, summary: ScreenRecorder.Summary?)] = [:]
    private var isRecovering = false
    @ObservationIgnored private var isWatchingLive = false
    /// Closed recordings' pictures and context lines, by id, read when a clip comes into view.
    /// A closed master and its log never change. Kept in memory only, nothing is written,
    /// and at most `cachedPictures` pictures, the least recently shown dropped first.
    private var pictures: [String: CGImage] = [:]
    @ObservationIgnored private var pictureUse: [String] = []
    private var contextLines: [String: String] = [:]
    /// The display each closed recording was made on, read with its context.
    private var displayNames: [String: String] = [:]
    /// The apps each closed recording used, read with its context: names only.
    private var usedApps: [String: [String]] = [:]
    /// Each closed recording's hands-on and hands-off time, read with its context.
    private var hands: [String: Hands] = [:]
    /// Recordings whose context was read, even when it named nothing.
    @ObservationIgnored private var contextRead: Set<String> = []
    /// Clips that came into view and wait for their details, and those being read.
    /// Read newest first: the clip a person stopped on, not the ones scrolled past.
    @ObservationIgnored private var wanted = PickQueue()
    /// Clips a search wants the context of. Read after `wanted`, from the log alone: never a picture.
    @ObservationIgnored private var wantedContext = PickQueue()
    /// Clips a search wanted that came into view too, so were read in full: if one leaves
    /// view before its read starts, the search still gets its context.
    @ObservationIgnored private var searchWantedAlso: Set<String> = []
    /// Context reads that finished and are not shown yet: published together, so a first
    /// search over a long library redraws the window a few times, not once per recording.
    @ObservationIgnored private var pendingContext: [String: String] = [:]
    @ObservationIgnored private var pendingNames: [String: String] = [:]
    @ObservationIgnored private var pendingApps: [String: [String]] = [:]
    @ObservationIgnored private var pendingHands: [String: Hands] = [:]
    @ObservationIgnored private var publishTimer: Task<Void, Never>?
    static let publishSeconds = 0.25
    /// How many times the context lines and display names were written: a test reads it.
    @ObservationIgnored package private(set) var contextPublishes = 0
    /// The ids whose pictures were asked of the decoder, in order: a test reads it.
    @ObservationIgnored package private(set) var pictureReadOrder: [String] = []
    /// Reads in flight that take no picture, and clips that came into view meanwhile and
    /// still need theirs.
    @ObservationIgnored private var readingContextOnly: Set<String> = []
    @ObservationIgnored private var needsPictureAfter: Set<String> = []
    /// Clips that came into view while still being recorded: `want` read nothing then, and
    /// the card does not appear again when the recording closes, so `refresh` asks for them
    /// once they are closed.
    @ObservationIgnored private var wantedWhileLive: Set<String> = []
    /// How many pictures have been decoded since launch: a test reads it to see that a search asks for none.
    @ObservationIgnored package private(set) var pictureReads = 0
    /// The playable copy's address, by recording id and kind, so a view asking again does not
    /// look at the folder again. Dropped when the copy is no longer listed.
    @ObservationIgnored private var copyURLs: [ExportKey: URL] = [:]
    @ObservationIgnored private var reading: Set<String> = []
    /// Failed reads by id: a recording gets three tries a launch.
    @ObservationIgnored private var failures: [String: Int] = [:]
    @ObservationIgnored private var previewTick = 0
    /// The day the list was last read on. The panel reads it, so it is drawn again when the
    /// day turns: its "Today", "Yesterday" and the overview's days follow the date, and the
    /// panel is otherwise drawn again only when what it shows changes.
    private(set) var listedDay = Calendar.current.startOfDay(for: Date())
    /// Each closed recording's per-app time, by id, read when the overview is opened. A
    /// closed log never changes. In memory only.
    @ObservationIgnored private var appSums: [String: [SessionContext.App]] = [:]
    @ObservationIgnored private var isReadingApps = false
    /// Per-app time across the library, most first; nil until the overview asks for it.
    private(set) var appTotals: [SessionContext.App]?

    private struct ExportKey: Hashable {
        let recording: String
        let kind: RecordingLibrary.Copy.Kind
    }

    /// The folder recordings are kept in, and where a new one goes.
    private let root: URL
    private let defaults: UserDefaults
    private var screenObserver: NSObjectProtocol?
    /// Tells the person when a recording stops and they did not stop it.
    private let alerts: any RecordingAlerts
    @ObservationIgnored private var watch: RecordingWatch?
    @ObservationIgnored private var sleepObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var activeObserver: NSObjectProtocol?
    @ObservationIgnored private var alertCheck: Task<Void, Never>?

    private enum Keys {
        static let playSpeed = "playSpeed"
        static let displayID = "displayID"
        static let appearance = "appearance"
        static let logsWindowTitles = "logsWindowTitles"
        static let clipLayout = "clipLayout"
        static let clipSort = "clipSort"
        static let overviewOpenInMenu = "overviewOpenInMenu"
        static let overviewOpenInWindow = "overviewOpenInWindow"
        static let workspaceShowsSidebar = "workspaceShowsSidebar"
        static let workspaceShowsInspector = "workspaceShowsInspector"
        static let workspaceFoldsShortClips = "workspaceFoldsShortClips"
        static let workspaceCollapsesEarlierDays = "workspaceCollapsesEarlierDays"
        static let workspaceShowsTimeline = "workspaceShowsTimeline"
        static let workspaceCollapsesLibrary = "workspaceCollapsesLibrary"
        static let workspaceCollapsesProjects = "workspaceCollapsesProjects"
        /// The folder name of the cut-off recording the person has been told about.
        static let reportedCutOff = "reportedCutOff"
    }

    package init(
        root: URL = RecordingLibrary.standardRoot, defaults: UserDefaults = .standard, alerts: (any RecordingAlerts)? = nil
    ) {
        self.root = root
        self.defaults = defaults
        self.alerts = alerts ?? (SystemAlerts.isAvailable ? SystemAlerts() : NoAlerts())
        if let speed = ShareExporter.Speed(rawValue: defaults.integer(forKey: Keys.playSpeed)) { playSpeed = speed }
        if let id = defaults.object(forKey: Keys.displayID) as? NSNumber { chosenDisplayID = id.uint32Value }
        if let raw = defaults.string(forKey: Keys.appearance), let choice = AppearanceChoice(rawValue: raw) { appearance = choice }
        if defaults.object(forKey: Keys.logsWindowTitles) != nil { logsWindowTitles = defaults.bool(forKey: Keys.logsWindowTitles) }
        presence = Presence(defaults: defaults)
        if let raw = defaults.string(forKey: Keys.clipLayout), let layout = ClipLayout(rawValue: raw) { clipLayout = layout }
        if let raw = defaults.string(forKey: Keys.clipSort), let sort = ClipSort(rawValue: raw) { clipSort = sort }
        overviewOpenInMenu = defaults.bool(forKey: Keys.overviewOpenInMenu)
        overviewOpenInWindow = defaults.bool(forKey: Keys.overviewOpenInWindow)
        if defaults.object(forKey: Keys.workspaceShowsSidebar) != nil { workspaceShowsSidebar = defaults.bool(forKey: Keys.workspaceShowsSidebar) }
        if defaults.object(forKey: Keys.workspaceShowsInspector) != nil { workspaceShowsInspector = defaults.bool(forKey: Keys.workspaceShowsInspector) }
        if defaults.object(forKey: Keys.workspaceFoldsShortClips) != nil { workspaceFoldsShortClips = defaults.bool(forKey: Keys.workspaceFoldsShortClips) }
        workspaceCollapsesEarlierDays = defaults.bool(forKey: Keys.workspaceCollapsesEarlierDays)
        if defaults.object(forKey: Keys.workspaceShowsTimeline) != nil { workspaceShowsTimeline = defaults.bool(forKey: Keys.workspaceShowsTimeline) }
        workspaceCollapsesLibrary = defaults.bool(forKey: Keys.workspaceCollapsesLibrary)
        workspaceCollapsesProjects = defaults.bool(forKey: Keys.workspaceCollapsesProjects)
        if let raw = defaults.string(forKey: Onboarding.stepKey), let step = OnboardingStep(rawValue: raw) { onboardingStep = step }
        updater.finishWork = { [weak self] in await self?.finishBeforeQuit() }
        releaseUpdater.isRecording = { [weak self] in self?.isRecording ?? false }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.displays = Self.connectedDisplays() }
        }
        // Asleep, no frames are saved and none are missed: the alarm must not go off on waking.
        let workspace = NSWorkspace.shared.notificationCenter
        sleepObservers = [
            workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.alerts.disarmStopAlarm() }
            },
            workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.watch?.woke(at: Date()) }
            },
        ]
        // Back from System Settings, most likely: the notice about notifications may be out of date.
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkAlerts() }
        }
        refresh()
        reportCutOff()
    }

    /// Asks macOS whether it will show notifications and puts up, or takes down, the notice
    /// that says it will not. Called when a recording starts (`asking`), every few seconds
    /// of one, when the app comes to the front and when a recording stops: the person can
    /// change the setting at any time, and the menu-bar panel opens without the app coming
    /// to the front.
    private func checkAlerts(asking: Bool = false) {
        guard alertCheck == nil else { return }
        guard phase == .recording || notice?.text == RecordingAlertText.notificationsOff else { return }
        alertCheck = Task { [weak self, alerts] in
            let allowed = await alerts.isAllowed(asking: asking)
            guard let self else { return }
            self.alertCheck = nil
            let next = RecordingAlertText.notice(allowed: allowed, recording: self.phase == .recording, showing: self.notice)
            if next != self.notice { self.notice = next }
        }
    }

    /// At launch: if the app went while recording, say so, once, with when the recording ends.
    private func reportCutOff() {
        guard let recording = RecordingLibrary.cutOff(in: recordings, reported: defaults.string(forKey: Keys.reportedCutOff))
        else { return }
        defaults.set(recording.name, forKey: Keys.reportedCutOff)
        Task {
            let summary = try? await Recovery.summary(of: recording.folder)
            // A recording started meanwhile cleared the notice; leave it be.
            guard phase == .idle, notice == nil else { return }
            notice = Notice(text: RecordingAlertText.cutOff(recording, summary: summary))
            onAttention?()
        }
    }

    /// Opens the window, from the menu-bar panel's button.
    func showWindow() {
        onAttention?()
    }

    package var isRecording: Bool { phase == .recording || phase == .paused || phase == .stopping }

    /// Starts the public build's update checks (Sparkle). Does nothing in a dev build.
    package func startReleaseUpdates() {
        releaseUpdater.start()
    }

    // MARK: Recording

    func toggle() {
        switch phase {
        case .idle: startRecording()
        case .recording, .paused: stopRecording()
        case .starting, .stopping: break
        }
    }

    /// Pause for a recording that runs, Resume for one that is paused.
    func togglePause() {
        switch phase {
        case .recording: pauseRecording()
        case .paused: resumeRecording()
        case .idle, .starting, .stopping: break
        }
    }

    /// Stops capturing and keeps the clip open. The stop alarm stands down: no frame is
    /// expected while paused, as while asleep.
    private func pauseRecording() {
        guard phase == .recording, let recorder else { return }
        phase = .paused
        pauses.pause(at: Date())
        watch = nil
        alerts.disarmStopAlarm()
        alerts.armPauseReminders(pausedAt: Date())
        livePreview = nil
        let earlier = pauseStep
        pauseStep = Task {
            await earlier?.value
            do {
                try await recorder.pause()
            } catch {
                guard self.recorder === recorder else { return }
                stopRecording(because: error.localizedDescription)
            }
        }
    }

    /// Starts capturing again into the same clip. When that cannot be done (the display is
    /// gone or another size), the recording is closed and the person is told.
    private func resumeRecording() {
        guard phase == .paused, let recorder, let started, !isResuming else { return }
        isResuming = true
        let earlier = pauseStep
        pauseStep = Task {
            await earlier?.value
            defer { isResuming = false }
            do {
                try await recorder.resume()
                guard self.recorder === recorder, phase == .paused else { return }
                pauses.resume(at: Date())
                alerts.disarmPauseReminders()
                watch = RecordingWatch(frames: recorder.progress().frames, at: Date())
                alerts.armStopAlarm(after: RecordingWatch.alarmDelay, started: started)
                phase = .recording
            } catch {
                guard self.recorder === recorder else { return }
                stopRecording(because: RecordingAlertText.couldNotResume(error.localizedDescription))
            }
        }
    }

    func startRecording() {
        guard phase == .idle, !updater.isRestarting else { return }
        notice = nil
        // Asks once and adds OneHertz to the Screen Recording list. macOS applies a new
        // grant only to a fresh launch of the app.
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            notice = Self.permissionNotice
            return
        }
        phase = .starting
        transition = Task { await performStart() }
    }

    func stopRecording(because reason: String? = nil) {
        switch phase {
        case .recording, .paused:
            phase = .stopping
            transition = Task { await performStop(because: reason) }
        case .starting:
            if let reason { pendingInterruption = reason }
        case .idle, .stopping:
            break
        }
    }

    private func performStart() async {
        let folder = SessionFolder.standard(startingAt: Date(), in: root)
        var options = ScreenRecorder.Options()
        options.displayID = recordedDisplay?.id
        options.displayName = recordedDisplay?.name
        options.logsWindowTitles = logsWindowTitles
        // Count posted clicks and scrolls from here on, for the log (`PostedInput`).
        PostedInput.shared.start()
        let recorder = ScreenRecorder(folder: folder, options: options)
        do {
            session = try await recorder.start { [weak self] reason in
                Task { @MainActor in self?.stopRecording(because: reason) }
            }
            self.recorder = recorder
            self.folder = folder
            started = Date()
            pauses = PauseClock()
            progress = ScreenRecorder.Progress()
            bytes = 0
            elapsed = 0
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "Recording the screen once a second")
            phase = .recording
            watch = RecordingWatch(at: Date())
            checkAlerts(asking: true)
            alerts.armStopAlarm(after: RecordingWatch.alarmDelay, started: Date())
            clock = Task { [weak self] in
                while !Task.isCancelled {
                    // The tolerance lets macOS wake for this together with the capture's own tick.
                    try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(100))
                    guard !Task.isCancelled else { break }
                    self?.update()
                }
            }
            transition = nil
            refresh()
            if let reason = pendingInterruption {
                pendingInterruption = nil
                stopRecording(because: reason)
            }
        } catch {
            phase = .idle
            transition = nil
            pendingInterruption = nil
            notice = ScreenRecorder.isPermissionDenied(error) ? Self.permissionNotice : Notice(text: error.localizedDescription)
            refresh()
        }
    }

    private func performStop(because reason: String?) async {
        clock?.cancel()
        clock = nil
        watch = nil
        var problem: String?
        if let recorder {
            do {
                let summary = try await recorder.stop()
                if let cut = summary.interruption ?? reason { problem = "The recording was cut short: \(cut)" }
            } catch {
                problem = error.localizedDescription
            }
        }
        // The movie is closed (or could not be): from here the app says what happened itself.
        alerts.disarmStopAlarm()
        alerts.disarmPauseReminders()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        recorder = nil
        folder = nil
        session = nil
        livePreview = nil
        phase = .idle
        transition = nil
        refresh()
        // "This recording" is over: the notice about notifications goes with it.
        notice = RecordingAlertText.notice(allowed: true, recording: false, showing: notice)
        if let problem {
            notice = Notice(text: problem)
            alerts.announce(title: RecordingAlertText.stoppedTitle, body: problem)
            onAttention?()
        }
        releaseUpdater.recordingDidStop()
    }

    private func update() {
        guard phase == .recording, let recorder, let folder, let started else { return }
        progress = recorder.progress()
        elapsed = pauses.recorded(since: started, at: Date())
        switch watch?.saw(frames: progress.frames, at: Date()) {
        case .push: alerts.armStopAlarm(after: RecordingWatch.alarmDelay, started: started)
        case .stalled:
            stopRecording(because: RecordingAlertText.stalledReason)
            return
        case .wait, nil: break
        }
        bytes = (try? FileManager.default.attributesOfItem(atPath: folder.master.path)[.size] as? Int) ?? bytes
        previewTick += 1
        if previewTick % RecordingAlertText.checkEvery == 0 { checkAlerts() }
        if previewTick % 2 == 1 { makePreview() }
        if Calendar.current.startOfDay(for: Date()) != listedDay { refresh() }
    }

    /// Takes a new live preview, only while the window or the menu-bar panel is on screen to
    /// show it: a recording runs all day, mostly with both closed, and each picture converts a
    /// full-size frame.
    private func makePreview() {
        guard phase == .recording, let recorder, !shownIn.isEmpty, !isMakingPreview else { return }
        isMakingPreview = true
        Task {
            let picture = await recorder.preview(maxWidth: Self.previewWidth)
            isMakingPreview = false
            // A stop may have landed while the picture was being made.
            if phase == .recording, self.recorder === recorder { livePreview = picture }
        }
    }

    /// Where the panel is on screen now: the window, the menu-bar panel, both or neither.
    @ObservationIgnored private var shownIn: Set<MenuPanel.Host> = []
    @ObservationIgnored private var isMakingPreview = false

    /// The window or the menu-bar panel came on screen or went. Coming on screen while
    /// recording takes a preview at once rather than at the next two-second tick.
    package func setShown(_ host: MenuPanel.Host, _ shown: Bool) {
        let wasShown = !shownIn.isEmpty
        if shown { shownIn.insert(host) } else { shownIn.subtract([host]) }
        if shown, !wasShown { makePreview() }
        if shown, Calendar.current.startOfDay(for: Date()) != listedDay { refresh() }
    }

    /// The values that change every second of a recording. Read only by the views that show
    /// them (through `MenuPanel`'s `live`), so these writes do not redraw the clips.
    package var liveCapture: LiveCapture {
        LiveCapture(
            elapsed: elapsed, frames: progress.frames, bytes: bytes, droppedFrames: progress.droppedFrames,
            preview: livePreview)
    }

    /// The live preview, for this app's own recording in progress; nothing for another one
    /// (`hz record`).
    package func livePicture(for recording: Recording) -> CGImage? {
        recording.isInProgress && recording.folder == folder ? livePreview : nil
    }

    /// Pixels across for the live preview and clip pictures: twice the card's width.
    static let previewWidth = 480
    static let pictureSize = 400

    /// Closes the movie and finishes any playback copy before the app quits.
    package func finishBeforeQuit() async {
        while phase != .idle {
            if phase == .recording || phase == .paused { stopRecording() }
            guard let transition else { break }
            await transition.value
        }
        for export in exports.values { await export.value }
        await sessionTask?.value
    }

    package var hasWorkInFlight: Bool { phase != .idle || !exports.isEmpty || sessionExport != nil }

    private static let permissionNotice = Notice(
        text: "OneHertz needs permission to record the screen. Allow OneHertz in System Settings › Privacy & Security, then quit OneHertz and open it again.",
        needsPermission: true)

    // MARK: Recordings

    func refresh() {
        // Set only when changed: each set redraws the panel, and it is opened often.
        let day = Calendar.current.startOfDay(for: Date())
        if day != listedDay { listedDay = day }
        let listed = RecordingLibrary.recordings(in: root, limit: .max, active: folder).map(withRecovered).map(withAway)
        if listed != recordings { recordings = listed }
        let madeSessions = RecordingLibrary.sessions(in: root)
        if madeSessions != sessions { sessions = madeSessions }
        let listedProjects = RecordingLibrary.projects(in: root)
        if listedProjects != projects { projects = listedProjects }
        let connected = Self.connectedDisplays()
        if connected != displays { displays = connected }
        let login = Self.currentLoginItem()
        if login != loginItem { loginItem = login }
        recoverUnclosed()
        lookAgainAtLiveRecordings()
        // Once the overview has been opened, its app totals follow the list.
        if appTotals != nil { readAppTotals() }
        measureAway()
        let ids = Set(recordings.map(\.id))
        for id in pictures.keys where !ids.contains(id) { pictures[id] = nil }
        pictureUse.removeAll { !ids.contains($0) }
        contextLines = contextLines.filter { ids.contains($0.key) }
        displayNames = displayNames.filter { ids.contains($0.key) }
        pendingContext = pendingContext.filter { ids.contains($0.key) }
        pendingNames = pendingNames.filter { ids.contains($0.key) }
        usedApps = usedApps.filter { ids.contains($0.key) }
        pendingApps = pendingApps.filter { ids.contains($0.key) }
        hands = hands.filter { ids.contains($0.key) }
        pendingHands = pendingHands.filter { ids.contains($0.key) }
        copyURLs = Self.playableShareURLs(recordings)
        contextRead.formIntersection(ids)
        wanted.retain(ids)
        wantedContext.retain(ids)
        searchWantedAlso.formIntersection(ids)
        // A clip in view that was still being recorded when it came into view is closed now.
        for recording in recordings where wantedWhileLive.contains(recording.id) && !recording.isInProgress {
            want(recording)
        }
        wantedWhileLive.formIntersection(ids)
        readDetails()
    }

    // MARK: Notes and projects

    /// Changes what the person noted about each recording: a new numbered notes file in its
    /// folder, the whole state, then the list again. A change that changes nothing writes
    /// nothing. Small files, written here on the main actor.
    private func note(_ changed: [Recording], _ change: (inout ClipNotes) -> Void) {
        var wrote = false
        for recording in changed {
            let old = recordingsByID[recording.id]?.notes ?? ClipNotes()
            var new = old
            change(&new)
            new = ClipNotes(title: new.title, favorite: new.favorite, project: new.project)
            guard (new.title, new.favorite, new.project) != (old.title, old.favorite, old.project) else { continue }
            do {
                try new.writeNew(in: recording.folder.url)
                wrote = true
                notesFailure = nil
            } catch {
                notesFailure = "The change to “\(recording.name)” could not be saved: \(error.localizedDescription)"
            }
        }
        if wrote { refresh() }
    }

    /// The person's own title for a recording; nil or empty goes back to the automatic one.
    package func setTitle(_ recording: Recording, _ title: String?) { note([recording]) { $0.title = title } }

    package func setFavorite(_ changed: [Recording], _ favorite: Bool) { note(changed) { $0.favorite = favorite } }

    /// Puts recordings in a project, by its id, or in none.
    package func setProject(_ changed: [Recording], _ project: ProjectList.Project.ID?) { note(changed) { $0.project = project } }

    /// Writes the project list as a new numbered file at the library's top level.
    private func keep(_ list: ProjectList?) {
        guard let list, list.projects != projects.projects else { return }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try list.writeNew(in: root)
            notesFailure = nil
            refresh()
        } catch {
            notesFailure = "The project list could not be saved: \(error.localizedDescription)"
        }
    }

    /// Makes a project and returns its id; nil for a name with nothing in it.
    @discardableResult
    package func newProject(named name: String, colour: ProjectList.Colour) -> ProjectList.Project.ID? {
        let id = UUID().uuidString
        guard let list = projects.adding(name: name, colour: colour, id: id) else { return nil }
        keep(list)
        return projects.project(id)?.id
    }

    package func renameProject(_ id: ProjectList.Project.ID, to name: String) { keep(projects.renaming(id, to: name)) }

    package func recolourProject(_ id: ProjectList.Project.ID, to colour: ProjectList.Colour) { keep(projects.recolouring(id, to: colour)) }

    /// Takes a project off the list. Its clips' notes are not touched: they show no project.
    package func removeProject(_ id: ProjectList.Project.ID) { keep(projects.removing(id)) }

    /// Light, dark or the system's, for every window of this app, the menu-bar panel included.
    package func applyAppearance() {
        NSApplication.shared.appearance = appearance.appearance
    }

    /// The picture and context line a closed clip shows. A recording in progress has neither:
    /// its live preview comes from `livePicture(for:)`, read by the picture alone, so the
    /// preview's updates do not redraw every clip.
    ///
    /// Called for every clip each time the panel is drawn, so it only reads: a clip coming
    /// into view (`want`) is what counts as using its picture.
    package func details(for recording: Recording) -> ClipDetails {
        if recording.isInProgress {
            return ClipDetails(displayName: recording.folder == folder ? recordedDisplay?.name : nil)
        }
        return ClipDetails(
            picture: pictures[recording.id], context: contextLines[recording.id], displayName: displayNames[recording.id],
            apps: usedApps[recording.id] ?? [], hands: hands[recording.id])
    }

    /// A clip came into view: read its picture and context if they are not in memory.
    package func want(_ recording: Recording) {
        let id = recording.id
        // Shown again: the last to be dropped.
        if pictures[id] != nil, pictureUse.last != id {
            pictureUse.removeAll { $0 == id }
            pictureUse.append(id)
        }
        if readingContextOnly.contains(id), pictures[id] == nil { needsPictureAfter.insert(id) }
        if recording.isInProgress { wantedWhileLive.insert(id) } else { wantedWhileLive.subtract([id]) }
        guard !recording.isInProgress, pictures[id] == nil || !contextRead.contains(id),
              !reading.contains(id), failures[id, default: 0] < Self.tries
        else { return }
        // Asked again while queued: now the newest.
        if wantedContext.contains(id) { searchWantedAlso.insert(id) }
        wantedContext.drop(id)
        wanted.push(id)
        readDetails()
    }

    /// A clip went out of view: its picture read, if it is still queued, is dropped. A read
    /// in flight, a picture in memory and a search's context read stay.
    package func unwant(_ recording: Recording) {
        let id = recording.id
        needsPictureAfter.subtract([id])
        wantedWhileLive.subtract([id])
        guard wanted.contains(id) else { return }
        wanted.drop(id)
        if searchWantedAlso.contains(id), !contextRead.contains(id) { wantedContext.push(id) }
        searchWantedAlso.subtract([id])
    }

    /// A search is looking at this clip: read its context line and display name from its log,
    /// and never its picture, so searching a long library decodes no frames. Does nothing for
    /// a recording whose context is already read, or one that was asked for in full.
    package func wantContext(_ recording: Recording) {
        let id = recording.id
        guard !recording.isInProgress, !contextRead.contains(id), !wanted.contains(id), !wantedContext.contains(id),
              !reading.contains(id), failures[id, default: 0] < Self.tries
        else { return }
        wantedContext.push(id)
        readDetails()
    }

    static let tries = 3
    /// About 360 KB each at 400 px: some 35 MB at most.
    static let cachedPictures = 96

    /// Reads wanted clips' pictures and context, two at a time, off the main actor, each
    /// after its time away is known: the picture comes from a stretch with someone there,
    /// and the context leaves the time away out.
    private func readDetails() {
        while reading.count < 2, let (recording, withPicture) = nextRead() {
            let id = recording.id
            reading.insert(id)
            let away = measuredAway[id]
            let needsPicture = withPicture && pictures[id] == nil
            let needsContext = !contextRead.contains(id)
            let knownDisplays = displays
            if needsPicture { pictureReads += 1; pictureReadOrder.append(id) } else if pictures[id] == nil { readingContextOnly.insert(id) }
            Task {
                let (picture, context, displayName, apps, measuredHands) = await Self.readDetails(
                    of: recording, away: away, picture: needsPicture, context: needsContext, displays: knownDisplays)
                reading.subtract([id])
                readingContextOnly.subtract([id])
                if needsPictureAfter.contains(id) {
                    needsPictureAfter.subtract([id])
                    if pictures[id] == nil, !wanted.contains(id) { wanted.push(id) }
                }
                if let picture { keep(picture, for: id) }
                if case .some(let line) = context {
                    contextRead.insert(id)
                    if let line { pendingContext[id] = line }
                    if !apps.isEmpty { pendingApps[id] = apps }
                    if let measuredHands { pendingHands[id] = measuredHands }
                }
                if let displayName { pendingNames[id] = displayName }
                if (needsPicture && picture == nil) || (needsContext && context == nil) {
                    failures[id, default: 0] += 1
                }
                readDetails()
                // A clip in view gets its text with its picture at once; a search's reads wait
                // for the others unless this was the last of them.
                if needsPicture || (reading.isEmpty && wanted.isEmpty && wantedContext.isEmpty) {
                    publishContext()
                } else if publishTimer == nil,
                          !pendingContext.isEmpty || !pendingNames.isEmpty || !pendingApps.isEmpty || !pendingHands.isEmpty {
                    publishTimer = Task {
                        try? await Task.sleep(for: .seconds(Self.publishSeconds))
                        publishContext()
                    }
                }
            }
        }
    }

    /// Writes the finished context reads in one go.
    private func publishContext() {
        publishTimer?.cancel()
        publishTimer = nil
        guard !pendingContext.isEmpty || !pendingNames.isEmpty || !pendingApps.isEmpty || !pendingHands.isEmpty else { return }
        contextLines.merge(pendingContext) { _, new in new }
        displayNames.merge(pendingNames) { _, new in new }
        usedApps.merge(pendingApps) { _, new in new }
        hands.merge(pendingHands) { _, new in new }
        pendingHands = [:]
        pendingContext = [:]
        pendingNames = [:]
        pendingApps = [:]
        contextPublishes += 1
    }

    /// The next recording to read whose time away is known: wanted clips first, in full, the
    /// newest asked for first, then the ones a search wants, from the log alone, in order.
    private func nextRead() -> (Recording, withPicture: Bool)? {
        func ready(_ id: String) -> Recording? {
            recordingsByID[id].flatMap { $0.summary == nil || measuredAway[id] != nil ? $0 : nil }
        }
        if let recording = wanted.pop(newestFirst: true, where: ready) {
            searchWantedAlso.subtract([recording.id])
            return (recording, true)
        }
        if let recording = wantedContext.pop(newestFirst: false, where: ready) { return (recording, false) }
        return nil
    }

    /// The picture, the context line and the display name, each nil when it could not be read,
    /// and the apps the recording used (`SessionContext.usedApps`, from the same read of the
    /// log as the line). The context is `.some(nil)` when the log was read but named nothing.
    /// The display name comes with the context: both are small files, no frame is decoded.
    /// So do the hands (`Hands.read`, the same log read once more), nil when the log has no
    /// measure of change.
    nonisolated private static func readDetails(
        of recording: Recording, away: TimeAway?, picture: Bool, context: Bool, displays: [DisplayChoice]
    ) async -> (CGImage?, String??, String?, [String], Hands?) {
        let second = Thumbnail.representativeSecond(frames: recording.summary?.frames ?? 0, away: away)
        let image = picture
            ? try? await Thumbnail.image(master: recording.folder.master, at: second, maxPixelSize: pictureSize)
            : nil
        let read: SessionContext?? = context ? try? SessionContext.read(folder: recording.folder, away: away) : nil
        let line: String?? = read.map { $0?.line }
        let apps = (read ?? nil)?.usedApps ?? []
        let hands = context ? ((try? Hands.read(folder: recording.folder, away: away ?? .none)) ?? nil) : nil
        return (image, line, context ? displayName(of: recording, displays: displays) : nil, apps, hands)
    }

    /// The name the display had when the recording was made: the one in `session.json`, else
    /// (older recordings) a connected display with the saved id, "Built-in Display", or the
    /// pixel size. The saved id can belong to a different monitor after the displays change,
    /// so an older recording may name the wrong one.
    nonisolated private static func displayName(of recording: Recording, displays: [DisplayChoice]) -> String? {
        guard let data = try? Data(contentsOf: recording.folder.session) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let session = try? decoder.decode(ScreenRecorder.Session.self, from: data) else { return nil }
        if let name = session.displayName, !name.isEmpty { return name }
        if let match = displays.first(where: { $0.id == session.displayID }) { return match.name }
        if CGDisplayIsBuiltin(session.displayID) != 0 { return "Built-in Display" }
        return "\(session.width)×\(session.height)"
    }

    private func keep(_ picture: CGImage, for id: String) {
        pictures[id] = picture
        pictureUse.removeAll { $0 == id }
        pictureUse.append(id)
        while pictureUse.count > Self.cachedPictures {
            pictures[pictureUse.removeFirst()] = nil
        }
    }

    /// A recording another process is making (`hz record`), or one cut off moments ago,
    /// counts as live while its master was written in the last ten seconds. Nothing else
    /// would list it again, and a cut-off one would say "Recording now" for good.
    private func lookAgainAtLiveRecordings() {
        guard !isWatchingLive, recordings.contains(where: { $0.isInProgress && $0.folder != folder }) else { return }
        isWatchingLive = true
        Task {
            try? await Task.sleep(for: .seconds(Self.liveCheckSeconds))
            isWatchingLive = false
            refresh()
        }
    }

    static let liveCheckSeconds = 2.0

    /// A recording that was never closed, with the summary read back from its master.
    private func withRecovered(_ recording: Recording) -> Recording {
        guard recording.summary == nil, !recording.isInProgress,
              let known = recovered[recording.id], known.bytes == recording.bytes, let summary = known.summary
        else { return recording }
        return Recording(
            folder: recording.folder, summary: summary, bytes: recording.bytes, isInProgress: false,
            playable: recording.playable, created: recording.created, away: recording.away,
            playableURLs: recording.playableURLs).with(notes: recording.notes)
    }

    /// Reads the length of recordings that were never closed (the app quit, the Mac lost
    /// power) from their masters, so their clips play and name their length like any other.
    private func recoverUnclosed() {
        guard !isRecovering else { return }
        let pending = recordings.filter {
            $0.summary == nil && !$0.isInProgress && recovered[$0.id]?.bytes != $0.bytes
        }
        guard !pending.isEmpty else { return }
        isRecovering = true
        Task {
            for recording in pending {
                recovered[recording.id] = (recording.bytes, try? await Recovery.summary(of: recording.folder))
            }
            isRecovering = false
            refresh()
        }
    }

    private func withAway(_ recording: Recording) -> Recording {
        var recording = recording
        recording.away = measuredAway[recording.id]
        return recording
    }

    /// Finds the time away in closed recordings not yet measured, so their rows and menus
    /// name the length their share copies will play. Reads logs and indexes, not frames.
    private func measureAway() {
        guard !isMeasuringAway else { return }
        let pending = recordings.filter { !$0.isInProgress && $0.summary != nil && measuredAway[$0.id] == nil }
        guard !pending.isEmpty else { return }
        isMeasuringAway = true
        Task {
            // Clips in view first, and each clip's picture starts as soon as its own time away
            // is known, not after the whole library's.
            while let recording = nextToMeasure() {
                measuredAway[recording.id] = (try? await TimeAway.measure(folder: recording.folder)) ?? TimeAway.none
                readDetails()
            }
            isMeasuringAway = false
            let measured = recordings.map(withAway)
            if measured != recordings { recordings = measured }
            readDetails()
        }
    }

    /// The next closed recording whose time away is not known, one that came into view first.
    private func nextToMeasure() -> Recording? {
        let pending = recordings.filter { !$0.isInProgress && $0.summary != nil && measuredAway[$0.id] == nil }
        return wanted.newest(in: pending.lazy.map(\.id)).flatMap { recordingsByID[$0] }
            ?? pending.first { wantedContext.contains($0.id) } ?? pending.first
    }

    /// Sums each closed recording's log by app, off the main actor, for the overview. Only
    /// logs not read before are read; the totals cover the recordings listed now.
    func readAppTotals() {
        guard !isReadingApps else { return }
        let closed = recordings.filter { !$0.isInProgress && $0.summary != nil }
        let pending = closed.filter { appSums[$0.id] == nil }
        func publish() {
            let listed = Set(closed.map(\.id))
            appSums = appSums.filter { listed.contains($0.key) }
            appTotals = UsageStats.apps(in: appSums.values.map { SessionContext(apps: $0, windows: [], seconds: 0) })
        }
        guard !pending.isEmpty else { return publish() }
        isReadingApps = true
        let away = measuredAway
        Task {
            for recording in pending {
                appSums[recording.id] = await Self.apps(of: recording, away: away[recording.id])
            }
            isReadingApps = false
            publish()
        }
    }

    nonisolated private static func apps(of recording: Recording, away: TimeAway?) async -> [SessionContext.App] {
        ((try? SessionContext.read(folder: recording.folder, away: away)) ?? nil)?.apps ?? []
    }

    /// The copy being made of this recording, and how far it has got (0 to 1). With several
    /// in flight, the one with the most left to do.
    func exporting(_ recording: Recording) -> (kind: RecordingLibrary.Copy.Kind, fraction: Double)? {
        exports.keys.filter { $0.recording == recording.id }
            .map { (kind: $0.kind, fraction: exportProgress[$0] ?? 0) }
            .min { $0.fraction < $1.fraction }
    }

    /// Opens the newest complete, current copy of this kind, making one first if there is none.
    func play(_ recording: Recording, _ kind: RecordingLibrary.Copy.Kind) {
        produce(recording, kind, opening: true)
    }

    /// Makes the copy of this kind if there is none, and opens nothing: the workspace's Export,
    /// which plays the result inline. Does nothing while a copy of this recording is being
    /// made, of any kind: a second export of the same recording cannot start.
    func make(_ recording: Recording, _ kind: RecordingLibrary.Copy.Kind) {
        guard exporting(recording) == nil else { return }
        produce(recording, kind, opening: false)
    }

    private func produce(_ recording: Recording, _ kind: RecordingLibrary.Copy.Kind, opening: Bool) {
        guard !updater.isRestarting, !recording.isInProgress, recording.folder != folder else { return }
        if let copy = RecordingLibrary.playableCopy(in: recording.folder, kind: kind) {
            if opening { openFile(copy) }
            return
        }
        // Opening a made copy is always fine; starting a second export of a recording is not.
        guard exporting(recording) == nil else { return }
        let key = ExportKey(recording: recording.id, kind: kind)
        guard exports[key] == nil else { return }
        let output = RecordingLibrary.nextCopyURL(in: recording.folder, kind: kind)
        let master = recording.folder.master
        exports[key] = Task {
            do {
                switch kind {
                case .original(let rate):
                    _ = try await Retimer.retime(master: master, to: output, framesPerSecond: rate)
                case .share(let speed, let height):
                    let away = (try? await TimeAway.measure(folder: recording.folder)) ?? TimeAway.none
                    _ = try await ShareExporter.export(
                        master: master, to: output, preset: .init(height: height, speed: speed), away: away
                    ) { fraction in
                        Task { @MainActor in self.exportReached(fraction, for: key) }
                    }
                }
                if opening { openFile(output) }
            } catch {
                notice = Notice(text: error.localizedDescription)
            }
            exports[key] = nil
            exportProgress[key] = nil
            refresh()
        }
    }

    /// Makes one share copy of several recordings, in the order given, at the chosen speed, as a
    /// new file in the Sessions folder, and shows it in Finder. The recordings are only
    /// read. One at a time; fewer than two closed recordings makes nothing.
    func makeSession(_ recordings: [Recording]) {
        // In the order given: oldest first from a day's button, the person's own from the inspector.
        let chosen = recordings.filter { !$0.isInProgress && $0.summary != nil && $0.folder != folder }
        guard chosen.count >= 2, sessionExport == nil, !updater.isRestarting else { return }
        let preset = ShareExporter.Preset(height: RecordingLibrary.Copy.Kind.standardHeight, speed: playSpeed)
        let sessions = RecordingLibrary.sessionsFolder(in: root)
        let known = measuredAway
        sessionExport = SessionExport(recordings: Set(chosen.map(\.id)))
        sessionTask = Task {
            do {
                try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
                var sources: [ShareExporter.Source] = []
                for recording in chosen {
                    let away: TimeAway
                    if let measured = known[recording.id] {
                        away = measured
                    } else {
                        away = (try? await TimeAway.measure(folder: recording.folder)) ?? TimeAway.none
                    }
                    sources.append(ShareExporter.Source(master: recording.folder.master, away: away))
                }
                let output = RecordingLibrary.newSessionURL(
                    in: sessions, first: chosen[0].name, clips: chosen.count, speed: preset.speed, height: preset.height)
                let result = try await ShareExporter.export(sources: sources, to: output, preset: preset) { fraction in
                    Task { @MainActor in
                        guard let now = self.sessionExport, fraction > now.fraction else { return }
                        self.sessionExport?.fraction = fraction
                    }
                }
                // The video is made; a sidecar that cannot be written must not hide it.
                try? SessionRecord(sources: sources, preset: preset, result: result).writeNew(beside: output)
                refresh()
                NSWorkspace.shared.activateFileViewerSelecting([output])
            } catch {
                notice = Notice(text: error.localizedDescription)
            }
            sessionExport = nil
            sessionTask = nil
        }
    }

    private func exportReached(_ fraction: Double, for key: ExportKey) {
        // A report can arrive after its export has ended, or behind a later one.
        guard exports[key] != nil else { return }
        exportProgress[key] = max(fraction, exportProgress[key] ?? 0)
    }

    /// Plays a made session video in the default player. Only a file in the list.
    func openSession(_ url: URL) {
        guard sessions.contains(where: { $0.url == url }) else { return }
        openFile(url)
    }

    func revealSession(_ url: URL) {
        guard sessions.contains(where: { $0.url == url }) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func openFile(_ url: URL) {
        if !NSWorkspace.shared.open(url) {
            notice = Notice(text: "Could not open \(url.lastPathComponent).")
        }
    }

    func reveal(_ recording: Recording) {
        NSWorkspace.shared.activateFileViewerSelecting([recording.folder.master])
    }

    /// Puts the path of the recording's master on the pasteboard.
    func copyPath(_ recording: Recording) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(recording.folder.master.path, forType: .string)
    }

    /// OneHertz never deletes or moves a file. This shows the recording's whole folder in
    /// Finder, selected, so the person can move it to the Trash there. Not for a recording
    /// in progress or the one this app is making.
    func showInFinderToDelete(_ recording: Recording) {
        guard !recording.isInProgress, recording.folder != folder else { return }
        NSWorkspace.shared.activateFileViewerSelecting([recording.folder.url])
    }

    /// The share copy the inspector plays: the one at the current speed if it is made, else
    /// any made share copy (the lowest speed, see `ClipPlayback.choose`), else
    /// nothing, and the inspector offers to make one. Never the master, which is 1 frame
    /// a second. Answered here, from the list the library read, so a view never asks the disk.
    package func playback(for recording: Recording) -> ClipPlayback {
        guard let kind = ClipPlayback.choose(from: recording.playable, speed: playSpeed) else { return .none }
        // Never lists a folder: `refresh()` (which also runs when a copy finishes) fills the
        // table, so a kind it found no file for stays "none" until the next refresh.
        guard let url = copyURLs[ExportKey(recording: recording.id, kind: kind)] else { return .none }
        return ClipPlayback(url: url, kind: kind)
    }

    /// The newest playable file of every share kind each listed recording offers, read when
    /// the library is. A kind that left `playable` has no entry.
    private static func playableShareURLs(_ recordings: [Recording]) -> [ExportKey: URL] {
        var urls: [ExportKey: URL] = [:]
        for recording in recordings {
            for (kind, url) in recording.playableURLs {
                if case .share = kind { urls[ExportKey(recording: recording.id, kind: kind)] = url }
            }
        }
        return urls
    }

    func openFolder() {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        NSWorkspace.shared.open(root)
    }

    // MARK: The first-run window

    /// The page the first-run window is on, kept so that reopening the app for the Screen
    /// Recording grant comes back to it.
    package private(set) var onboardingStep = OnboardingStep.welcome
    package private(set) var screenAccess = ScreenAccess.notAsked
    package private(set) var notificationAccess = NotificationAccess.unavailable
    /// What macOS says about recording the screen. A test sets its own.
    @ObservationIgnored package var screenProbe: @MainActor () -> Bool = { CGPreflightScreenCaptureAccess() }
    @ObservationIgnored package var screenRequest: @MainActor () -> Void = { _ = CGRequestScreenCaptureAccess() }
    @ObservationIgnored private lazy var hadScreenAccessAtLaunch = screenProbe()
    @ObservationIgnored private var accessCheck: Task<Void, Never>?
    /// Set by the app: closes the first-run window and opens the workspace.
    @ObservationIgnored package var onOnboardingFinished: (@MainActor () -> Void)?
    /// Set by the app: opens the first-run window again (Preferences).
    @ObservationIgnored package var onShowWelcome: (@MainActor () -> Void)?

    /// Whether the first-run window opens at this launch. It lists the library's folder.
    package func needsOnboarding(environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        Onboarding.isNeeded(
            done: defaults.bool(forKey: Onboarding.doneKey), hasScreenAccess: hadScreenAccessAtLaunch,
            hasRecordings: !RecordingLibrary.recordings(in: root, limit: 1).isEmpty, environment: environment)
    }

    package var onboardingState: OnboardingState {
        OnboardingState(
            step: onboardingStep, screen: screenAccess, notifications: notificationAccess,
            canReopen: SystemAlerts.isAvailable)
    }

    package func setOnboardingStep(_ step: OnboardingStep) {
        guard step != onboardingStep else { return }
        onboardingStep = step
        defaults.set(step.rawValue, forKey: Onboarding.stepKey)
    }

    /// Reads both permissions from macOS. The first-run window calls it once a second while
    /// it shows: the person changes them in System Settings. Nothing is set unless changed.
    package func checkAccess() {
        let screen = ScreenAccess.resolve(
            atLaunch: hadScreenAccessAtLaunch, now: screenProbe(), asked: defaults.bool(forKey: Onboarding.askedScreenKey))
        if screen != screenAccess { screenAccess = screen }
        guard accessCheck == nil else { return }
        accessCheck = Task { [weak self, alerts] in
            let access = await alerts.access()
            guard let self else { return }
            self.accessCheck = nil
            if access != self.notificationAccess { self.notificationAccess = access }
        }
    }

    /// macOS puts its Screen Recording dialog to the person once; after that the switch is
    /// in System Settings.
    package func askForScreenAccess() {
        if defaults.bool(forKey: Onboarding.askedScreenKey) {
            openScreenRecordingSettings()
        } else {
            defaults.set(true, forKey: Onboarding.askedScreenKey)
            screenRequest()
        }
        checkAccess()
    }

    package func askForNotifications() {
        Task { [weak self, alerts] in
            _ = await alerts.isAllowed(asking: true)
            self?.checkAccess()
        }
    }

    package func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Opens the app again so that macOS applies a new Screen Recording grant, after any
    /// recording and copy has finished. Only an app bundle can.
    package func reopen() {
        guard SystemAlerts.isAvailable else { return }
        Task {
            await finishBeforeQuit()
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            configuration.allowsRunningApplicationSubstitution = false
            configuration.environment = ProcessInfo.processInfo.environment
            _ = try? await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
            NSApplication.shared.terminate(nil)
        }
    }

    package func finishOnboarding() {
        defaults.set(true, forKey: Onboarding.doneKey)
        defaults.removeObject(forKey: Onboarding.stepKey)
        onboardingStep = .welcome
        onOnboardingFinished?()
    }

    /// From Preferences: the first-run window again, from its first page.
    package func showWelcome() {
        setOnboardingStep(.welcome)
        onShowWelcome?()
    }

    func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func dismissNotice() {
        notice = nil
    }

    // MARK: Displays

    /// The display the next recording uses: the chosen one if it is connected, else the main display.
    var recordedDisplay: DisplayChoice? {
        displays.first { $0.id == chosenDisplayID } ?? displays.first
    }

    func chooseDisplay(_ id: UInt32) {
        guard phase == .idle else { return }
        chosenDisplayID = id
        defaults.set(NSNumber(value: id), forKey: Keys.displayID)
    }

    /// The built-in display is named "Built-in Display": macOS's own names for it ("Built-in
    /// Liquid Retina XDR Display") do not fit beside the Record button.
    static func connectedDisplays() -> [DisplayChoice] {
        let main = CGMainDisplayID()
        let found = NSScreen.screens.compactMap { screen -> DisplayChoice? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            let id = number.uint32Value
            return DisplayChoice(id: id, name: CGDisplayIsBuiltin(id) != 0 ? "Built-in Display" : screen.localizedName)
        }
        return found.filter { $0.id == main } + found.filter { $0.id != main }
    }

    // MARK: Settings

    /// The copy a row's play button opens.
    var primaryCopy: RecordingLibrary.Copy.Kind {
        .share(speed: playSpeed, height: RecordingLibrary.Copy.Kind.standardHeight)
    }

    var settings: MenuSettings {
        MenuSettings(
            playSpeed: playSpeed, loginItem: loginItem,
            checksAutomatically: releaseUpdater.isAvailable ? releaseUpdater.checksAutomatically : nil,
            appearance: appearance, logsWindowTitles: logsWindowTitles, layout: clipLayout, sort: clipSort, presence: presence,
            foldsShortClips: workspaceFoldsShortClips, collapsesEarlierDays: workspaceCollapsesEarlierDays,
            showsDayTimeline: workspaceShowsTimeline,
            collapsesLibrary: workspaceCollapsesLibrary, collapsesProjects: workspaceCollapsesProjects)
    }

    /// Opens OneHertz when the person logs in, through macOS's login items. macOS may ask
    /// the person to allow it in System Settings first; then this opens that page.
    func setOpensAtLogin(_ on: Bool) {
        guard loginItem != .unavailable else { return }
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            notice = Notice(text: "Could not change Open at Login: \(error.localizedDescription)")
        }
        loginItem = Self.currentLoginItem()
        if on, loginItem == .needsApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    /// Only an app bundle can be a login item: `swift run` and the snapshot tool cannot.
    static func currentLoginItem() -> MenuSettings.LoginItem {
        guard Bundle.main.bundleURL.pathExtension == "app", Bundle.main.bundleIdentifier != nil else { return .unavailable }
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        case .notRegistered, .notFound: return .off
        @unknown default: return .off
        }
    }

    // MARK: Updates

    /// Where updates stand, for the footer. Nil in a build that has no way to update.
    var updateState: UpdateState? {
        if updater.isAvailable {
            let status: UpdateStatus =
                if updater.isRestarting { .restarting }
                else if updater.isBuilding { .building }
                else if updater.readyApp != nil { .readyToRestart }
                else if updater.hasError { .failed(message: updater.message ?? "The update could not be built.") }
                else if updater.isUpToDate { .upToDate }
                else { .check(enabled: true) }
            let help = updater.isUpToDate && !updater.hasError
                ? "Up to date with the local source. Click to check again."
                : updater.readyApp != nil ? updater.message : AppUpdater.checkHelp
            return UpdateState(status: status, help: help, hasLog: updater.logURL != nil)
        }
        if releaseUpdater.isAvailable {
            let status: UpdateStatus =
                if releaseUpdater.isWaitingForRecording { .waitingForRecording }
                else if let version = releaseUpdater.availableVersion { .available(version: version) }
                else if releaseUpdater.isUpToDate { .upToDate }
                else { .check(enabled: releaseUpdater.canCheckForUpdates) }
            return UpdateState(status: status)
        }
        return nil
    }

    var updateActions: UpdateActions {
        var actions = UpdateActions()
        if updater.isAvailable {
            actions.check = { [updater] in updater.build() }
            actions.restart = { [updater] in updater.restart() }
            actions.showLog = { [updater] in
                if let log = updater.logURL { NSWorkspace.shared.open(log) }
            }
        } else if releaseUpdater.isAvailable {
            actions.check = { [releaseUpdater] in releaseUpdater.checkForUpdates() }
        }
        return actions
    }
}

/// Ids waiting to be read. A set answers "is it queued" at once; the array keeps the order.
/// Dropping an id only leaves the set, and a stale or repeated array entry is skipped when
/// reached, so no operation scans the queue except taking the next one.
private struct PickQueue {
    private var order: [String] = []
    private var queued: Set<String> = []

    var isEmpty: Bool { queued.isEmpty }
    func contains(_ id: String) -> Bool { queued.contains(id) }

    /// Queues the id as the newest; one already queued becomes the newest.
    mutating func push(_ id: String) {
        queued.insert(id)
        order.append(id)
        if order.count > 2 * queued.count + 64 { compact() }
    }

    mutating func drop(_ id: String) { queued.subtract([id]) }

    mutating func retain(_ ids: Set<String>) {
        queued.formIntersection(ids)
        compact()
    }

    /// The first (or newest) queued item for which `item` answers, taken out of the queue.
    /// An id queued twice (dropped, then queued again) is found at whichever entry comes first
    /// in the direction asked, and its other entry is skipped later as no longer queued.
    mutating func pop<T>(newestFirst: Bool, where item: (String) -> T?) -> T? {
        var index = newestFirst ? order.count - 1 : 0
        while order.indices.contains(index) {
            let id = order[index]
            index += newestFirst ? -1 : 1
            guard queued.contains(id), let found = item(id) else { continue }
            queued.subtract([id])
            return found
        }
        return nil
    }

    /// The newest queued id among `ids`.
    func newest(in ids: some Sequence<String>) -> String? {
        let candidates = Set(ids).intersection(queued)
        return order.last { candidates.contains($0) }
    }

    private mutating func compact() {
        var seen: Set<String> = []
        order = order.reversed().filter { queued.contains($0) && seen.insert($0).inserted }.reversed()
    }
}
