import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

@MainActor
@Suite struct OverviewTests {
    private func recording(_ name: String, at created: Date, seconds: Double, playable: Set<RecordingLibrary.Copy.Kind> = []) -> Recording {
        Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")),
            summary: ScreenRecorder.Summary(frames: Int(seconds), repeatedFrames: 0, droppedFrames: 0, seconds: seconds, bytes: 9),
            bytes: 9, isInProgress: false, playable: playable, created: created)
    }

    @Test func theOverviewSitsAboveTheClipsAndOpensInPlaceNamingAppsOnly() {
        let created = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func panel(open: Bool, apps: [SessionContext.App]?) -> MenuPanel {
            MenuPanel(
                capture: CaptureState(phase: .ready), recordings: [recording("a", at: created, seconds: 1800)], update: nil,
                settings: MenuSettings(showsOverview: open), apps: apps, now: created.addingTimeInterval(3600))
        }
        // Closed: the three numbers and the clips, together.
        let closed = panel(open: false, apps: nil).labels
        #expect(closed.contains { $0.hasPrefix("overview [closed]") && $0.hasSuffix("Today 30 min; Last 7 days 30 min; Streak 1 day") })
        #expect(closed.contains { $0.hasPrefix("clip: ") })
        #expect(!closed.contains { $0.hasPrefix("  apps in front") })

        // Open: the details as well, and the clips are still there.
        let reading = panel(open: true, apps: nil).labels
        #expect(reading.contains { $0.hasPrefix("overview [open]") })
        #expect(reading.contains { $0.hasPrefix("clip: ") })
        #expect(reading.contains("  30 min recorded on 1 day. Clips average 30 min; the longest ran 30 min."))
        #expect(reading.contains("  apps in front: \(OverviewStrip.readingApps)"))

        let read = panel(open: true, apps: [SessionContext.App(name: "Figma", seconds: 1500)]).labels
        #expect(read.contains("  apps in front: Figma 25 min"))
    }

    @Test func anEmptyLibraryShowsNoOverview() {
        let panel = MenuPanel(capture: CaptureState(phase: .ready), recordings: [], update: nil, settings: MenuSettings(showsOverview: true))
        #expect(!panel.labels.contains { $0.hasPrefix("overview") })
    }

    @Test func theMenuAndTheWindowEachRememberWhetherTheOverviewIsOpen() throws {
        let suite = "onehertz-tests-\(UUID().uuidString)"
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("onehertz-tests").appendingPathComponent(UUID().uuidString)
        let first = RecorderModel(root: root, defaults: try #require(UserDefaults(suiteName: suite)), alerts: NoAlerts())
        #expect(!first.overviewOpenInMenu && !first.overviewOpenInWindow)
        first.overviewOpenInWindow = true
        let second = RecorderModel(root: root, defaults: try #require(UserDefaults(suiteName: suite)), alerts: NoAlerts())
        #expect(second.overviewOpenInWindow && !second.overviewOpenInMenu)
    }

    @Test func clipsSortedByDateSitUnderDayHeadingsWithTheDaysTotal() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let noon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 12))!
        let list = [
            recording("today-long", at: noon.addingTimeInterval(-3600), seconds: 1320),
            recording("today-test-1", at: noon.addingTimeInterval(-7200), seconds: 4),
            recording("today-test-2", at: noon.addingTimeInterval(-7300), seconds: 16),
            recording("yesterday", at: noon.addingTimeInterval(-86_400), seconds: 600),
            // One short clip alone is not folded, and neither is a short one that has a copy.
            recording("older-short", at: noon.addingTimeInterval(-3 * 86_400), seconds: 20),
            recording("older-copied", at: noon.addingTimeInterval(-3 * 86_400 - 60), seconds: 30, playable: [.standard]),
        ]
        func sections(_ sort: ClipSort) -> [ClipSection] {
            ClipSection.sections(sort.sorted(list).map { Clip(recording: $0) }, sort: sort, now: noon, calendar: calendar)
        }
        let byDay = sections(.newest)
        #expect(byDay.map(\.title) == ["Today", "Yesterday", "Tue, Dec 1"])
        #expect(byDay.map(\.total) == ["22 min · 3 clips", "10 min · 1 clip", "50 s · 2 clips"])
        #expect(byDay[0].folded.count == 2 && byDay[0].foldTitle == "2 clips under a minute")
        #expect(byDay[0].shown(unfolded: false).map(\.recording.name) == ["today-long"])
        #expect(byDay[0].shown(unfolded: true).count == 3)
        #expect(byDay[2].folded.isEmpty)
        // The row stays in place and says what a press does: show when shut, hide when open.
        #expect(byDay[0].foldLabel(unfolded: false) == "Show 2 clips under a minute · 20 s")
        #expect(byDay[0].foldLabel(unfolded: true) == "Hide 2 clips under a minute · 20 s")
        #expect(byDay[0].labels.contains { $0.hasPrefix("folded: Show 2 clips under a minute") })

        // By length or size there are no days to head, and nothing is folded.
        let flat = sections(.longest)
        #expect(flat.count == 1 && flat[0].title == nil && flat[0].folded.isEmpty && flat[0].clips.count == 6)
    }

    @Test func aCardLeadsWithWhatWasOnScreenAndHowLongItRan() {
        let created = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let clip = Clip(
            recording: recording("a", at: created, seconds: 1320, playable: [.standard]),
            details: ClipDetails(context: "Figma · Menubar UI"))
        #expect(clip.headline == "Figma · Menubar UI")
        // The recorded length, not the 22 s its 60× copy plays.
        #expect(clip.recordedLength == "22 min" && clip.playLength == "22 s")
        #expect(clip.detailLabel(grouped: true) == "\(Format.time(created)) · [60×]")
        #expect(clip.detail(grouped: false).hasPrefix(clip.title))
        // Size is in the help, off the card.
        #expect(clip.lengthHelp.contains(clip.size))
        #expect(Clip(recording: recording("b", at: created, seconds: 16)).recordedLength == "16 s")
        #expect(Clip(recording: recording("c", at: created, seconds: 16)).headline == "Clip")
    }
}
