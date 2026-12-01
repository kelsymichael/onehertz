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
    private var previewTick = 0

    private struct ExportKey: Hashable {
        let recording: String
        let kind: RecordingLibrary.Copy.Kind
    }

    /// The folder recordings are kept in, and where a new one goes.
    private let root: URL
    private let defaults: UserDefaults
    private var screenObserver: NSObjectProtocol?

    private enum Keys {
        static let playSpeed = "playSpeed"
        static let displayID = "displayID"
        static let appearance = "appearance"
        static let logsWindowTitles = "logsWindowTitles"
        static let clipLayout = "clipLayout"
    }

    package init(root: URL = RecordingLibrary.standardRoot, defaults: UserDefaults = .standard) {
        self.root = root
        self.defaults = defaults
        if let speed = ShareExporter.Speed(rawValue: defaults.integer(forKey: Keys.playSpeed)) { playSpeed = speed }
        if let id = defaults.object(forKey: Keys.displayID) as? NSNumber { chosenDisplayID = id.uint32Value }
        if let raw = defaults.string(forKey: Keys.appearance), let choice = AppearanceChoice(rawValue: raw) { appearance = choice }
        if defaults.object(forKey: Keys.logsWindowTitles) != nil { logsWindowTitles = defaults.bool(forKey: Keys.logsWindowTitles) }
        if let raw = defaults.string(forKey: Keys.clipLayout), let layout = ClipLayout(rawValue: raw) { clipLayout = layout }
        updater.finishWork = { [weak self] in await self?.finishBeforeQuit() }
        releaseUpdater.isRecording = { [weak self] in self?.isRecording ?? false }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.displays = Self.connectedDisplays() }
        }
        refresh()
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
            clock = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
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
        var problem: String?
        if let recorder {
            do {
                let summary = try await recorder.stop()
                if let cut = summary.interruption ?? reason { problem = "The recording was cut short: \(cut)" }
            } catch {
                problem = error.localizedDescription
            }
        }
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        recorder = nil
        folder = nil
        session = nil
        livePreview = nil
        phase = .idle
        transition = nil
        refresh()
        if let problem {
            notice = Notice(text: problem)
            onAttention?()
        }
        releaseUpdater.recordingDidStop()
    }

    private func update() {
        guard phase == .recording, let recorder, let folder, let started else { return }
        progress = recorder.progress()
        elapsed = Date().timeIntervalSince(started)
        bytes = (try? FileManager.default.attributesOfItem(atPath: folder.master.path)[.size] as? Int) ?? bytes
        previewTick += 1
        if previewTick % 2 == 1 {
            Task {
                let picture = await recorder.preview(maxWidth: Self.previewWidth)
                // A stop may have landed while the picture was being made.
                if phase == .recording { livePreview = picture }
            }
        }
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
        recordings = RecordingLibrary.recordings(in: root, limit: .max, active: folder).map(withAway)
        displays = Self.connectedDisplays()
        loginItem = Self.currentLoginItem()
        measureAway()
        let listed = Set(recordings.map(\.id))
        for id in pictures.keys where !listed.contains(id) { pictures[id] = nil }
        pictureUse.removeAll { !listed.contains($0) }
        contextLines = contextLines.filter { listed.contains($0.key) }
        contextRead.formIntersection(listed)
        wanted.removeAll { !listed.contains($0) }
        readDetails()
    }

    /// Light, dark or the system's, for every window of this app, the menu-bar panel included.
    package func applyAppearance() {
        NSApplication.shared.appearance = appearance.appearance
    }

    /// The picture and context line a clip shows. This app's own recording in progress shows
    /// the live preview; another one in progress (`hz record`) shows nothing yet.
    package func details(for recording: Recording) -> ClipDetails {
        if recording.isInProgress {
            return ClipDetails(picture: recording.folder == folder ? livePreview : nil, context: nil)
        }
        if pictures[recording.id] != nil {
            pictureUse.removeAll { $0 == recording.id }
            pictureUse.append(recording.id)
        }
        return ClipDetails(picture: pictures[recording.id], context: contextLines[recording.id])
    }

    /// A clip came into view: read its picture and context if they are not in memory.
    package func want(_ recording: Recording) {
        let id = recording.id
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
            for recording in pending {
                measuredAway[recording.id] = (try? await TimeAway.measure(folder: recording.folder)) ?? TimeAway.none
            }
            isMeasuringAway = false
            recordings = recordings.map(withAway)
            measureAway()
            readDetails()
        }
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
            appearance: appearance, logsWindowTitles: logsWindowTitles, layout: clipLayout)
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
