import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// Which copies a clip already has, and the order of the list.
@MainActor
@Suite struct ClipListTests {
    private func recording(
        _ name: String, day: Int, seconds: Double?, bytes: Int, live: Bool = false,
        playable: Set<RecordingLibrary.Copy.Kind> = []
    ) -> Recording {
        Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")),
            summary: seconds.map { ScreenRecorder.Summary(frames: Int($0), repeatedFrames: 0, droppedFrames: 0, seconds: $0, bytes: bytes) },
            bytes: bytes, isInProgress: live, playable: playable,
            created: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(day) * 86_400))
    }

    @Test func aClipNamesTheCopiesItAlreadyHas() {
        let none = Clip(recording: recording("a", day: 1, seconds: 600, bytes: 1))
        #expect(none.made.isEmpty && none.madeHelp == nil)
        #expect(!none.labels().contains { $0.contains("copies made") })

        let some = Clip(recording: recording("b", day: 1, seconds: 600, bytes: 1, playable: [
            .share(speed: .x120, height: 1080), .share(speed: .x60, height: 1080), .original(framesPerSecond: 120),
        ]))
        // Small copies by speed, then the full-size one.
        #expect(some.made == ["60×", "120×", "Full"])
        #expect(some.lengthHelp.hasSuffix("Copies made: 60×, 120×, Full."))
        #expect(some.labels().contains("  copies made: 60× 120× Full"))
        #expect(some.tags.map(\.text) == ["60×", "120×", "Full"] && some.detailLabel(grouped: true).hasSuffix("[60×] [120×] [Full]"))
        // The share menu ticks the ones that exist and only those.
        let ticked = some.labels().filter { $0.hasPrefix("      ✓") }
        #expect(ticked.count == 3)
        #expect(ticked.contains { $0.contains("· 60×") } && ticked.contains { $0.contains("· 120×") })
        #expect(!ticked.contains { $0.contains("240×") })
    }

    @Test func clipsSortByDateLengthAndSizeWithTheLiveOneFirst() {
        let list = [
            recording("old-long", day: 1, seconds: 3000, bytes: 50),
            recording("mid-open", day: 2, seconds: nil, bytes: 900),
            recording("new-short", day: 3, seconds: 20, bytes: 400),
            recording("live", day: 0, seconds: nil, bytes: 5, live: true),
        ]
        func names(_ sort: ClipSort) -> [String] { sort.sorted(list).map(\.name) }
        #expect(names(.newest) == ["live", "new-short", "mid-open", "old-long"])
        #expect(names(.oldest) == ["live", "old-long", "mid-open", "new-short"])
        // A recording with no length sorts as the shortest.
        #expect(names(.longest) == ["live", "old-long", "new-short", "mid-open"])
        #expect(names(.largest) == ["live", "mid-open", "new-short", "old-long"])
    }

    @Test func thePanelListsClipsInTheChosenOrder() throws {
        let list = [recording("a", day: 3, seconds: 20, bytes: 1), recording("b", day: 1, seconds: 3000, bytes: 1)]
        let panel = MenuPanel(
            capture: CaptureState(phase: .ready), recordings: list, update: nil,
            settings: MenuSettings(sort: .longest))
        let lines = panel.labels
        #expect(lines.filter { $0.hasPrefix("clip: ") }.count == 2)
        // The longer one, a day older, comes first: its line gives the date, as a flat list does.
        let first = try #require(lines.firstIndex { $0.hasPrefix("clip: ") })
        #expect(lines[first + 1] == "  50 min · " + Clip(recording: list[1]).title)
        #expect(!lines.contains { $0.hasPrefix("day: ") })
        #expect(panel.labels.contains { $0.contains("sort menu:") && $0.contains("[Longest First]") })
    }

    @Test func theSortIsKeptBetweenLaunches() throws {
        let suite = "onehertz-tests-\(UUID().uuidString)"
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("onehertz-tests").appendingPathComponent(UUID().uuidString)
        let first = RecorderModel(root: root, defaults: try #require(UserDefaults(suiteName: suite)), alerts: NoAlerts())
        #expect(first.settings.sort == .newest)
        first.clipSort = .largest
        let second = RecorderModel(root: root, defaults: try #require(UserDefaults(suiteName: suite)), alerts: NoAlerts())
        #expect(second.settings.sort == .largest)
    }
}
