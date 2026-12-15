import AppKit
import OneHertzCore
import UserNotifications

/// How the person hears that a recording stopped when they did not stop it.
///
/// A recording once ended with the app (research/2026-12-04/quit-while-recording) and the
/// person found out an hour of work later, on pressing Stop. So there are two ways to be
/// told, and both are system notifications with a sound:
///
/// - `announce`, at once, from the app: the recording was cut short and the app is alive.
/// - the stop alarm, for when the app is not: a notification scheduled a little ahead and
///   pushed further ahead only while frames keep reaching the movie. If the app is killed,
///   crashes or hangs, or the recorder stops saving frames, nobody pushes it and macOS
///   delivers it. Stopping the recording takes it back.
@MainActor
package protocol RecordingAlerts: AnyObject {
    /// Whether macOS will show this app's notifications, read from the system each time:
    /// the person can change it in System Settings while the app runs. `asking` first asks
    /// to show them, which macOS puts to the person once.
    func isAllowed(asking: Bool) async -> Bool
    /// Schedules the stop alarm `seconds` from now, in place of one already waiting.
    func armStopAlarm(after seconds: TimeInterval, started: Date)
    func disarmStopAlarm()
    /// Schedules the reminders that a recording is still paused (`PauseReminder.delays`
    /// from now), in place of any already waiting.
    func armPauseReminders(pausedAt: Date)
    func disarmPauseReminders()
    /// Tells the person now.
    func announce(title: String, body: String)
    /// What macOS says about this app's notifications now, for the first-run window.
    func access() async -> NotificationAccess
}

extension RecordingAlerts {
    /// Nothing to ask unless the alerts are macOS's own.
    package func access() async -> NotificationAccess { .unavailable }
}

/// The alarm's timing, and when to push it. Plain values, so it can be tested.
package struct RecordingWatch: Equatable, Sendable {
    /// How long after the last saved frame the alarm goes off.
    package static let alarmDelay: TimeInterval = 30
    /// The alarm is pushed at most this often.
    package static let pushEvery: TimeInterval = 5
    /// No frame saved for this long while recording: the recording is stopped and announced.
    package static let stallLimit: TimeInterval = 30

    package enum Step: Equatable, Sendable {
        /// Frames are arriving: push the alarm.
        case push
        /// Frames are arriving and the alarm was pushed a moment ago, or none arrived yet.
        case wait
        /// No frame for `stallLimit`: the recording has stalled.
        case stalled
    }

    private var frames: Int
    private var advanced: Date
    private var pushed: Date?

    package init(frames: Int = 0, at now: Date) {
        self.frames = frames
        advanced = now
    }

    /// Called every second with the frames saved so far.
    package mutating func saw(frames: Int, at now: Date) -> Step {
        if frames > self.frames {
            self.frames = frames
            advanced = now
            if let pushed, now.timeIntervalSince(pushed) < Self.pushEvery { return .wait }
            pushed = now
            return .push
        }
        return now.timeIntervalSince(advanced) >= Self.stallLimit ? .stalled : .wait
    }

    /// The Mac slept: time passed with no frames, and none were expected.
    package mutating func woke(at now: Date) {
        advanced = now
        pushed = nil
    }
}

/// The reminders that a recording is still paused: a forgotten pause loses the same hours
/// as a recording that stopped by itself. Scheduled with macOS when the pause begins and
/// taken back at Resume and Stop. A fixed few, not a repeat without end: if the app is
/// killed while paused, nothing is left to take a repeating one back.
package enum PauseReminder {
    /// Seconds after the pause began: 10 minutes, half an hour, an hour.
    package static let delays: [TimeInterval] = [600, 1800, 3600]
    package static let title = "OneHertz is still paused"
    package static func body(pausedAt: Date) -> String {
        "Paused since \(pausedAt.formatted(date: .omitted, time: .shortened)). Nothing is being recorded. Open OneHertz to resume or stop."
    }
}

/// How long a recording has recorded, leaving its pauses out. Plain values, so it can be tested.
package struct PauseClock: Equatable, Sendable {
    private var paused: TimeInterval = 0
    private var pausedAt: Date?

    package init() {}

    package var isPaused: Bool { pausedAt != nil }

    package mutating func pause(at now: Date) {
        if pausedAt == nil { pausedAt = now }
    }

    package mutating func resume(at now: Date) {
        guard let pausedAt else { return }
        paused += max(0, now.timeIntervalSince(pausedAt))
        self.pausedAt = nil
    }

    /// Seconds recorded from `start` to `now`: the time between, less every pause, the one
    /// still going included.
    package func recorded(since start: Date, at now: Date) -> TimeInterval {
        let open = pausedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
        return max(0, now.timeIntervalSince(start) - paused - open)
    }
}

package enum RecordingAlertText {
    /// Why a paused recording was closed instead of going on.
    package static func couldNotResume(_ why: String) -> String { "it could not go on after the pause (\(why))" }

    package static let stoppedTitle = "OneHertz stopped recording"
    package static func alarmBody(started: Date) -> String {
        "The recording started at \(started.formatted(date: .omitted, time: .shortened)) is no longer saving frames. Open OneHertz to start a new one."
    }
    package static let stalledReason = "no frame was saved for \(Int(RecordingWatch.stallLimit)) seconds"
    package static let notificationsOff = "OneHertz cannot tell you if this recording stops by itself: its notifications are turned off. Allow them in System Settings › Notifications › OneHertz."

    /// How often a recording asks macOS again whether notifications are allowed.
    package static let checkEvery = 5

    /// The notice to show once macOS has said whether notifications are allowed. Only the
    /// notice about notifications is put up or taken down; any other stays.
    package static func notice(
        allowed: Bool, recording: Bool, showing: RecorderModel.Notice?
    ) -> RecorderModel.Notice? {
        let off = RecorderModel.Notice(text: notificationsOff)
        if showing == off { return allowed || !recording ? nil : off }
        return showing ?? (allowed || !recording ? nil : off)
    }

    /// For the next launch after the app went mid-recording.
    package static func cutOff(_ recording: Recording, summary: ScreenRecorder.Summary?) -> String {
        let started = recording.created.map { " started \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""
        guard let summary, let created = recording.created else {
            return "OneHertz quit while recording. The recording\(started) was not closed; what was saved is in the list."
        }
        let end = created.addingTimeInterval(summary.seconds)
        return "OneHertz quit while recording. The recording\(started) stops at \(end.formatted(date: .omitted, time: .shortened)), after \(Format.clock(summary.seconds)). Nothing after that was captured."
    }
}

extension RecordingLibrary {
    /// The newest recording, if the app went while making it: no summary, not being
    /// written now, and not already reported.
    package static func cutOff(in recordings: [Recording], reported: String?) -> Recording? {
        guard let newest = recordings.first, newest.summary == nil, !newest.isInProgress, newest.name != reported
        else { return nil }
        return newest
    }
}

/// Does nothing: `swift run`, the snapshot tool and tests have no app bundle to notify from.
@MainActor
package final class NoAlerts: RecordingAlerts {
    package init() {}
    package func isAllowed(asking: Bool) async -> Bool { true }
    package func armStopAlarm(after seconds: TimeInterval, started: Date) {}
    package func disarmStopAlarm() {}
    package func armPauseReminders(pausedAt: Date) {}
    package func disarmPauseReminders() {}
    package func announce(title: String, body: String) {}
}

/// macOS notifications. Only from an app bundle: the notification centre raises without one.
@MainActor
package final class SystemAlerts: NSObject, RecordingAlerts, UNUserNotificationCenterDelegate {
    static let alarmID = "onehertz.stop-alarm"
    static let reminderIDs = PauseReminder.delays.indices.map { "onehertz.pause-reminder.\($0)" }

    package static var isAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    private let center = UNUserNotificationCenter.current()

    package override init() {
        super.init()
        center.delegate = self
        // An alarm left by a run that ended badly has been delivered or is stale.
        center.removePendingNotificationRequests(withIdentifiers: [Self.alarmID] + Self.reminderIDs)
    }

    package func isAllowed(asking: Bool) async -> Bool {
        await Self.isAllowed(asking: asking)
    }

    /// Off the main actor. The answer is the system's setting as it is now, never what the
    /// request returned: that is false for any failure, and says nothing about a later change.
    nonisolated private static func isAllowed(asking: Bool) async -> Bool {
        let center = UNUserNotificationCenter.current()
        if asking { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
        return shows(await center.notificationSettings().authorizationStatus)
    }

    package func access() async -> NotificationAccess {
        await Self.access()
    }

    nonisolated private static func access() async -> NotificationAccess {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .denied
        default: .allowed
        }
    }

    /// Only a plain no counts as turned off. Not yet asked, or allowed quietly, is not.
    nonisolated package static func shows(_ status: UNAuthorizationStatus) -> Bool {
        status != .denied
    }

    package func armStopAlarm(after seconds: TimeInterval, started: Date) {
        let content = Self.content(title: RecordingAlertText.stoppedTitle, body: RecordingAlertText.alarmBody(started: started))
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        // The same identifier: this takes the place of the alarm already waiting.
        center.add(UNNotificationRequest(identifier: Self.alarmID, content: content, trigger: trigger))
    }

    package func armPauseReminders(pausedAt: Date) {
        let content = Self.content(title: PauseReminder.title, body: PauseReminder.body(pausedAt: pausedAt))
        // The same identifiers: these take the place of reminders already waiting.
        for (id, delay) in zip(Self.reminderIDs, PauseReminder.delays) {
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }

    package func disarmPauseReminders() {
        center.removePendingNotificationRequests(withIdentifiers: Self.reminderIDs)
    }

    package func disarmStopAlarm() {
        center.removePendingNotificationRequests(withIdentifiers: [Self.alarmID])
    }

    package func announce(title: String, body: String) {
        center.add(UNNotificationRequest(
            identifier: UUID().uuidString, content: Self.content(title: title, body: body), trigger: nil))
    }

    private static func content(title: String, body: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        return content
    }

    /// Shown even while OneHertz is the app in front.
    nonisolated package func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
