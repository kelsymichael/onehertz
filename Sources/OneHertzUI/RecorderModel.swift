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
        case idle, starting, recording, stopping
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
    package private(set) var recordings: [Recording] = []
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
    private var clock: Task<Void, Never>?
    /// Keeps App Nap from slowing the once-a-second tick while the window is closed.
    private var activity: NSObjectProtocol?
    /// The start or stop in flight. Quit waits for it.
    private var transition: Task<Void, Never>?
    /// An interruption that arrived while the recording was still starting.
    private var pendingInterruption: String?
    /// Playback copies being made.
    private var exports: [ExportKey: Task<Void, Never>] = [:]
    /// How far each of them has got, 0 to 1. A re-timed copy takes milliseconds and never
    /// reports; a share copy decodes every frame and takes seconds.
    private var exportProgress: [ExportKey: Double] = [:]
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
    /// Recordings whose context was read, even when it named nothing.
    @ObservationIgnored private var contextRead: Set<String> = []
    /// Clips that came into view and wait for their details, and those being read.
    @ObservationIgnored private var wanted: [String] = []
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
        if let raw = defaults.string(forKey: Keys.clipLayout), let layout = ClipLayout(rawValue: raw) { clipLayout = layout }
        if let raw = defaults.string(forKey: Keys.clipSort), let sort = ClipSort(rawValue: raw) { clipSort = sort }
        overviewOpenInMenu = defaults.bool(forKey: Keys.overviewOpenInMenu)
        overviewOpenInWindow = defaults.bool(forKey: Keys.overviewOpenInWindow)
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

    package var isRecording: Bool { phase == .recording || phase == .stopping }

    /// Starts the public build's update checks (Sparkle). Does nothing in a dev build.
    package func startReleaseUpdates() {
        releaseUpdater.start()
    }

    // MARK: Recording

    func toggle() {
        switch phase {
        case .idle: startRecording()
        case .recording: stopRecording()
        case .starting, .stopping: break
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
        case .recording:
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
        options.logsWindowTitles = logsWindowTitles
        let recorder = ScreenRecorder(folder: folder, options: options)
        do {
            session = try await recorder.start { [weak self] reason in
                Task { @MainActor in self?.stopRecording(because: reason) }
            }
            self.recorder = recorder
            self.folder = folder
            started = Date()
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
        elapsed = Date().timeIntervalSince(started)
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
            if phase == .recording { stopRecording() }
            guard let transition else { break }
            await transition.value
        }
        for export in exports.values { await export.value }
    }

    package var hasWorkInFlight: Bool { phase != .idle || !exports.isEmpty }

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
        contextRead.formIntersection(ids)
        wanted.removeAll { !ids.contains($0) }
        readDetails()
    }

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
        if recording.isInProgress { return ClipDetails() }
        return ClipDetails(picture: pictures[recording.id], context: contextLines[recording.id])
    }

    /// A clip came into view: read its picture and context if they are not in memory.
    package func want(_ recording: Recording) {
        let id = recording.id
        // Shown again: the last to be dropped.
        if pictures[id] != nil, pictureUse.last != id {
            pictureUse.removeAll { $0 == id }
            pictureUse.append(id)
        }
        guard !recording.isInProgress, pictures[id] == nil || !contextRead.contains(id),
              !wanted.contains(id), !reading.contains(id), failures[id, default: 0] < Self.tries
        else { return }
        wanted.append(id)
        readDetails()
    }

    static let tries = 3
    /// About 360 KB each at 400 px: some 35 MB at most.
    static let cachedPictures = 96

    /// Reads wanted clips' pictures and context, two at a time, off the main actor, each
    /// after its time away is known: the picture comes from a stretch with someone there,
    /// and the context leaves the time away out.
    private func readDetails() {
        while reading.count < 2,
              let index = wanted.firstIndex(where: { id in
                  recordings.first { $0.id == id }.map { $0.summary == nil || measuredAway[id] != nil } ?? false
              }) {
            let id = wanted[index]
            wanted.removeSubrange(index...index)
            guard let recording = recordings.first(where: { $0.id == id }) else { continue }
            reading.insert(id)
            let away = measuredAway[id]
            let needsPicture = pictures[id] == nil
            let needsContext = !contextRead.contains(id)
            Task {
                let (picture, context) = await Self.readDetails(of: recording, away: away, picture: needsPicture, context: needsContext)
                reading.subtract([id])
                if let picture { keep(picture, for: id) }
                if case .some(let line) = context {
                    contextRead.insert(id)
                    contextLines[id] = line
                }
                if (needsPicture && picture == nil) || (needsContext && context == nil) {
                    failures[id, default: 0] += 1
                }
                readDetails()
            }
        }
    }

    /// The picture and the context line, each nil when it could not be read. The context is
    /// `.some(nil)` when the log was read but named nothing.
    nonisolated private static func readDetails(
        of recording: Recording, away: TimeAway?, picture: Bool, context: Bool
    ) async -> (CGImage?, String??) {
        let second = Thumbnail.representativeSecond(frames: recording.summary?.frames ?? 0, away: away)
        let image = picture
            ? try? await Thumbnail.image(master: recording.folder.master, at: second, maxPixelSize: pictureSize)
            : nil
        let line: String?? = context
            ? (try? SessionContext.read(folder: recording.folder, away: away)).map { $0?.line }
            : nil
        return (image, line)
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
            playable: recording.playable, created: recording.created, away: recording.away)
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
        return pending.first { wanted.contains($0.id) } ?? pending.first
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
        guard !updater.isRestarting, !recording.isInProgress, recording.folder != folder else { return }
        if let copy = RecordingLibrary.playableCopy(in: recording.folder, kind: kind) {
            openFile(copy)
            return
        }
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
                        Task { @MainActor [weak self] in self?.exportReached(fraction, for: key) }
                    }
                }
                openFile(output)
            } catch {
                notice = Notice(text: error.localizedDescription)
            }
            exports[key] = nil
            exportProgress[key] = nil
            refresh()
        }
    }

    private func exportReached(_ fraction: Double, for key: ExportKey) {
        // A report can arrive after its export has ended, or behind a later one.
        guard exports[key] != nil else { return }
        exportProgress[key] = max(fraction, exportProgress[key] ?? 0)
    }

    private func openFile(_ url: URL) {
        if !NSWorkspace.shared.open(url) {
            notice = Notice(text: "Could not open \(url.lastPathComponent).")
        }
    }

    func reveal(_ recording: Recording) {
        NSWorkspace.shared.activateFileViewerSelecting([recording.folder.master])
    }

    func openFolder() {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        NSWorkspace.shared.open(root)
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
            appearance: appearance, logsWindowTitles: logsWindowTitles, layout: clipLayout, sort: clipSort)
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
