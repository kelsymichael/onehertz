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
    /// Asks, once, to show notifications. `denied` is called when the person has said no.
    func prepare(denied: @escaping @MainActor () -> Void)
    /// Schedules the stop alarm `seconds` from now, in place of one already waiting.
    func armStopAlarm(after seconds: TimeInterval, started: Date)
    func disarmStopAlarm()
    /// Tells the person now.
    func announce(title: String, body: String)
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

package enum RecordingAlertText {
    package static let stoppedTitle = "OneHertz stopped recording"
    package static func alarmBody(started: Date) -> String {
        "The recording started at \(started.formatted(date: .omitted, time: .shortened)) is no longer saving frames. Open OneHertz to start a new one."
    }
    package static let stalledReason = "no frame was saved for \(Int(RecordingWatch.stallLimit)) seconds"
    package static let notificationsOff = "OneHertz cannot tell you if this recording stops by itself: its notifications are turned off. Allow them in System Settings › Notifications › OneHertz."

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
    package func prepare(denied: @escaping @MainActor () -> Void) {}
    package func armStopAlarm(after seconds: TimeInterval, started: Date) {}
    package func disarmStopAlarm() {}
    package func announce(title: String, body: String) {}
}

/// macOS notifications. Only from an app bundle: the notification centre raises without one.
@MainActor
package final class SystemAlerts: NSObject, RecordingAlerts, UNUserNotificationCenterDelegate {
    static let alarmID = "onehertz.stop-alarm"

    package static var isAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    private let center = UNUserNotificationCenter.current()

    package override init() {
        super.init()
        center.delegate = self
        // An alarm left by a run that ended badly has been delivered or is stale.
        center.removePendingNotificationRequests(withIdentifiers: [Self.alarmID])
    }

    package func prepare(denied: @escaping @MainActor () -> Void) {
        let center = self.center
        Task {
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            if !granted { denied() }
        }
    }

    package func armStopAlarm(after seconds: TimeInterval, started: Date) {
        let content = Self.content(title: RecordingAlertText.stoppedTitle, body: RecordingAlertText.alarmBody(started: started))
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        // The same identifier: this takes the place of the alarm already waiting.
        center.add(UNNotificationRequest(identifier: Self.alarmID, content: content, trigger: trigger))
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
