import Foundation
import Testing
import UserNotifications
@testable import OneHertzCore
@testable import OneHertzUI

/// A recording that stops by itself must be heard about. The alarm is a notification macOS
/// holds and delivers unless the app keeps pushing it ahead, so these hold the pushing to
/// "only while frames are being saved".
@Suite struct RecordingAlertsTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// The notice once stayed up for the whole recording after the person had allowed
    /// notifications in System Settings: it was decided once, at the start.
    @Test func theNoticeAboutNotificationsFollowsTheSettingAsItIsNow() {
        let off = RecorderModel.Notice(text: RecordingAlertText.notificationsOff)
        let other = RecorderModel.Notice(text: "The recording was cut short: the display went away")
        // Turned off while recording: the notice goes up. Allowed again: it comes down.
        #expect(RecordingAlertText.notice(allowed: false, recording: true, showing: nil) == off)
        #expect(RecordingAlertText.notice(allowed: false, recording: true, showing: off) == off)
        #expect(RecordingAlertText.notice(allowed: true, recording: true, showing: off) == nil)
        #expect(RecordingAlertText.notice(allowed: true, recording: true, showing: nil) == nil)
        // It is about "this recording": with none running it is never shown.
        #expect(RecordingAlertText.notice(allowed: false, recording: false, showing: nil) == nil)
        #expect(RecordingAlertText.notice(allowed: false, recording: false, showing: off) == nil)
        // Another notice is never replaced or removed by this check.
        for allowed in [true, false] {
            for recording in [true, false] {
                #expect(RecordingAlertText.notice(allowed: allowed, recording: recording, showing: other) == other)
            }
        }
    }

    @Test func onlyAPlainNoCountsAsNotificationsTurnedOff() {
        #expect(!SystemAlerts.shows(.denied))
        #expect(SystemAlerts.shows(.authorized))
        #expect(SystemAlerts.shows(.provisional))
        #expect(SystemAlerts.shows(.notDetermined))
    }

    @Test func theAlarmIsPushedOnlyWhileFramesKeepArriving() {
        var watch = RecordingWatch(at: start)
        var pushes: [Int] = []
        // A frame a second for a minute.
        for second in 1...60 where watch.saw(frames: second, at: start.addingTimeInterval(Double(second))) == .push {
            pushes.append(second)
        }
        #expect(pushes == [1, 6, 11, 16, 21, 26, 31, 36, 41, 46, 51, 56])
        // Pushed often enough that the alarm never goes off during a healthy recording.
        #expect(RecordingWatch.pushEvery * 2 < RecordingWatch.alarmDelay)
    }

    @Test func aRecordingThatStopsSavingFramesIsNeverPushedAgainAndIsCalledStalled() {
        var watch = RecordingWatch(at: start)
        #expect(watch.saw(frames: 1, at: start.addingTimeInterval(1)) == .push)
        // The recorder goes quiet at frame 1: no push, so the alarm waiting in macOS fires.
        for second in 2..<31 {
            #expect(watch.saw(frames: 1, at: start.addingTimeInterval(Double(second))) == .wait)
        }
        #expect(watch.saw(frames: 1, at: start.addingTimeInterval(31)) == .stalled)
    }

    @Test func aRecordingThatNeverSavesAFrameIsStalledToo() {
        var watch = RecordingWatch(at: start)
        #expect(watch.saw(frames: 0, at: start.addingTimeInterval(29)) == .wait)
        #expect(watch.saw(frames: 0, at: start.addingTimeInterval(30)) == .stalled)
    }

    @Test func timeAsleepIsNotAStall() {
        var watch = RecordingWatch(at: start)
        #expect(watch.saw(frames: 5, at: start.addingTimeInterval(5)) == .push)
        // Eight hours asleep: no frames, and none expected.
        let woke = start.addingTimeInterval(8 * 3600)
        watch.woke(at: woke)
        #expect(watch.saw(frames: 5, at: woke.addingTimeInterval(1)) == .wait)
        // The first frame after waking arms the alarm again at once.
        #expect(watch.saw(frames: 6, at: woke.addingTimeInterval(2)) == .push)
    }

    private func recording(_ name: String, closed: Bool, live: Bool = false) -> Recording {
        Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/tmp/onehertz-tests/\(name)")),
            summary: closed ? ScreenRecorder.Summary(frames: 10, repeatedFrames: 0, droppedFrames: 0, seconds: 10, bytes: 1) : nil,
            bytes: 1, isInProgress: live, playable: [], created: start)
    }

    @Test func onlyTheNewestRecordingLeftOpenIsReportedAndOnlyOnce() {
        let open = recording("b", closed: false)
        let older = recording("a", closed: false)
        #expect(RecordingLibrary.cutOff(in: [open, older], reported: nil) == open)
        #expect(RecordingLibrary.cutOff(in: [open, older], reported: "b") == nil)
        // An old one left open under a newer closed one is history, not news.
        #expect(RecordingLibrary.cutOff(in: [recording("c", closed: true), open], reported: nil) == nil)
        // One being written now (`hz record` in another process) was not cut off.
        #expect(RecordingLibrary.cutOff(in: [recording("d", closed: false, live: true)], reported: nil) == nil)
        #expect(RecordingLibrary.cutOff(in: [], reported: nil) == nil)
    }

    @Test func theLaunchNoticeSaysWhenTheRecordingEnds() {
        let summary = ScreenRecorder.Summary(frames: 1316, repeatedFrames: 0, droppedFrames: 0, seconds: 1316, bytes: 1)
        let text = RecordingAlertText.cutOff(recording("b", closed: false), summary: summary)
        #expect(text.contains("OneHertz quit while recording"))
        #expect(text.contains("after 21:56"))
        #expect(text.contains("Nothing after that was captured"))
        // A master too broken to read still gets a notice.
        #expect(RecordingAlertText.cutOff(recording("b", closed: false), summary: nil).contains("was not closed"))
    }

    // MARK: Pausing

    @Test func aPausedRecordingCountsOnlyTheTimeItRecorded() {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }
        var clock = PauseClock()
        #expect(clock.recorded(since: start, at: at(90)) == 90 && !clock.isPaused)
        clock.pause(at: at(100))
        // Paused, the time stands still.
        #expect(clock.isPaused)
        #expect(clock.recorded(since: start, at: at(100)) == 100)
        #expect(clock.recorded(since: start, at: at(1300)) == 100)
        // A second Pause while paused changes nothing.
        clock.pause(at: at(500))
        clock.resume(at: at(1300))
        #expect(!clock.isPaused)
        #expect(clock.recorded(since: start, at: at(1330)) == 130)
        // Two pauses add up; a Resume with no pause changes nothing.
        clock.resume(at: at(1340))
        clock.pause(at: at(1400))
        clock.resume(at: at(1460))
        #expect(clock.recorded(since: start, at: at(1500)) == 240)
    }

    @Test func aRecordingThatCannotGoOnSaysWhy() {
        #expect(RecordingAlertText.couldNotResume("the display is gone") == "it could not go on after the pause (the display is gone)")
    }

    @Test func aPausedRecordingRemindsAFewTimesAndThenStops() {
        // Ten minutes, half an hour, an hour: later each time, and a fixed few.
        #expect(PauseReminder.delays == [600, 1800, 3600])
        #expect(PauseReminder.delays == PauseReminder.delays.sorted())
        #expect(PauseReminder.title == "OneHertz is still paused")
        let body = PauseReminder.body(pausedAt: Date(timeIntervalSinceReferenceDate: 800_000_000))
        #expect(body.hasPrefix("Paused since ") && body.contains("Nothing is being recorded"))
    }

    @Test @MainActor func everyReminderHasItsOwnIdentifierApartFromTheAlarm() {
        #expect(SystemAlerts.reminderIDs.count == PauseReminder.delays.count)
        #expect(Set(SystemAlerts.reminderIDs).count == SystemAlerts.reminderIDs.count)
        #expect(!SystemAlerts.reminderIDs.contains(SystemAlerts.alarmID))
    }
}
