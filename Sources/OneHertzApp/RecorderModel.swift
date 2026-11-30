import AppKit
import CoreGraphics
import Observation
import OneHertzCore

/// Everything the menu and the window show and do. Lives on the main actor; the recorder
/// does its own work on its own queue.
@MainActor
@Observable
final class RecorderModel {
    enum Phase: Equatable {
        case idle, starting, recording, stopping
    }

    struct Notice: Equatable {
        var text: String
        /// True when the fix is to allow OneHertz to record the screen, then relaunch it.
        var needsPermission = false
    }

    static let shared = RecorderModel()

    private(set) var phase = Phase.idle
    private(set) var session: ScreenRecorder.Session?
    private(set) var progress = ScreenRecorder.Progress()
    private(set) var bytes = 0
    private(set) var elapsed: TimeInterval = 0
    private(set) var notice: Notice?
    private(set) var recordings: [Recording] = []
    /// Dev builds: rebuilds the local checkout.
    let updater = AppUpdater()
    /// Public builds: Sparkle updates from the release feed.
    let releaseUpdater = ReleaseUpdater()

    /// Called when something needs the user's attention while they may not be looking,
    /// such as a recording cut short. The app shows its window.
    var onAttention: (@MainActor () -> Void)?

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
    /// Playback copies being made, keyed "folder path#fps".
    private var exports: [String: Task<Void, Never>] = [:]

    private init() {
        refresh()
    }

    var isRecording: Bool { phase == .recording || phase == .stopping }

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
        let folder = SessionFolder.standard(startingAt: Date())
        let recorder = ScreenRecorder(folder: folder)
        do {
            session = try await recorder.start { reason in
                Task { @MainActor in RecorderModel.shared.stopRecording(because: reason) }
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
    }

    /// Closes the movie and finishes any playback copy before the app quits.
    func finishBeforeQuit() async {
        while phase != .idle {
            if phase == .recording { stopRecording() }
            guard let transition else { break }
            await transition.value
        }
        for export in exports.values { await export.value }
    }

    var hasWorkInFlight: Bool { phase != .idle || !exports.isEmpty }

    private static let permissionNotice = Notice(
        text: "OneHertz needs permission to record the screen. Allow OneHertz in System Settings › Privacy & Security, then quit OneHertz and open it again.",
        needsPermission: true)

    // MARK: Recordings

    func refresh() {
        recordings = RecordingLibrary.recordings(active: folder)
    }

    func isExporting(_ recording: Recording, framesPerSecond: Int) -> Bool {
        exports["\(recording.id)#\(framesPerSecond)"] != nil
    }

    /// Opens the newest complete copy at this rate, making one first if there is none.
    func play(_ recording: Recording, framesPerSecond: Int) {
        guard !updater.isRestarting, !recording.isInProgress, recording.folder != folder else { return }
        if let copy = RecordingLibrary.playableCopy(in: recording.folder, framesPerSecond: framesPerSecond) {
            openFile(copy)
            return
        }
        let key = "\(recording.id)#\(framesPerSecond)"
        guard exports[key] == nil else { return }
        let output = RecordingLibrary.nextCopyURL(in: recording.folder, framesPerSecond: framesPerSecond)
        exports[key] = Task {
            do {
                _ = try await Retimer.retime(master: recording.folder.master, to: output, framesPerSecond: framesPerSecond)
                openFile(output)
            } catch {
                notice = Notice(text: error.localizedDescription)
            }
            exports[key] = nil
            refresh()
        }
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
        let root = RecordingLibrary.standardRoot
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
}
