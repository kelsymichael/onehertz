import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// The model's side of the workspace, on a library of made-up recordings in a new folder
/// under the temporary directory. Nothing here captures the screen or reads the real library.
@MainActor
@Suite struct WorkspaceModelTests {
    /// A library of one closed recording: a placeholder master, a summary, a context log
    /// naming "Notes · Draft", and a `session.json` that names the display.
    private func library(displayName: String? = "Desk Monitor") throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("onehertz-tests").appendingPathComponent(UUID().uuidString)
        let folder = SessionFolder(url: root.appendingPathComponent("2026-01-02_03-04-05"))
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        try Data([0]).write(to: folder.master, options: .withoutOverwriting)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let summary = ScreenRecorder.Summary(frames: 60, repeatedFrames: 0, droppedFrames: 0, seconds: 60, bytes: 1)
        try encoder.encode(summary).write(to: folder.summary, options: .withoutOverwriting)
        let session = ScreenRecorder.Session(
            version: "0", started: Date(timeIntervalSinceReferenceDate: 800_000_000), displayID: 1, displayName: displayName,
            width: 640, height: 360, scale: 2, profile: MasterProfile.best(width: 640, height: 360), quality: 0.75, colour: "made up")
        try encoder.encode(session).write(to: folder.session, options: .withoutOverwriting)
        let lines = (0..<60).map { #"{"frame":\#($0),"app":"example.notes","appName":"Notes","idle":0,"title":"Draft"}"# }
        try Data(lines.joined(separator: "\n").utf8).write(to: folder.context, options: .withoutOverwriting)
        return root
    }

    private func model(_ root: URL, suite: String = "onehertz-tests-\(UUID().uuidString)") throws -> RecorderModel {
        RecorderModel(root: root, defaults: try #require(UserDefaults(suiteName: suite)), alerts: NoAlerts())
    }

    @Test func aSearchReadsContextAndDisplayNameAndDecodesNoPicture() async throws {
        let model = try model(try library())
        let recording = try #require(model.recordings.first)
        #expect(!recording.isInProgress)
        #expect(model.details(for: recording).context == nil)
        model.wantContext(recording)
        for _ in 0..<100 where model.details(for: recording).context == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        let details = model.details(for: recording)
        #expect(details.context == "Notes · Draft")
        #expect(details.displayName == "Desk Monitor")
        #expect(details.picture == nil)
        #expect(model.pictureReads == 0)
        // Asking again changes nothing.
        model.wantContext(recording)
        #expect(model.pictureReads == 0)
    }

    @Test func aClipComingIntoViewStillGetsItsPictureAfterASearchReadItsContext() async throws {
        let model = try model(try library())
        let recording = try #require(model.recordings.first)
        model.wantContext(recording)
        model.want(recording)
        for _ in 0..<100 where model.pictureReads == 0 {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(model.pictureReads == 1)
    }

    @Test func aDisplayNameIsOptionalInSessionJson() throws {
        let encoder = JSONEncoder()
        let session = ScreenRecorder.Session(
            version: "0", started: Date(timeIntervalSinceReferenceDate: 800_000_000), displayID: 1, displayName: nil,
            width: 640, height: 360, scale: 2, profile: MasterProfile.best(width: 640, height: 360), quality: 0.75, colour: "made up")
        let data = try encoder.encode(session)
        #expect(!String(decoding: data, as: UTF8.self).contains("displayName"))
        #expect(try JSONDecoder().decode(ScreenRecorder.Session.self, from: data).displayName == nil)
        var options = ScreenRecorder.Options()
        #expect(options.displayName == nil)
        options.displayName = "Built-in Display"
        #expect(options.displayName == "Built-in Display")
    }

    @Test func theSidebarAndInspectorVisibilityIsKeptBetweenLaunches() throws {
        let root = try library()
        let suite = "onehertz-tests-\(UUID().uuidString)"
        let first = try model(root, suite: suite)
        #expect(first.workspaceShowsSidebar && first.workspaceShowsInspector)
        first.workspaceShowsSidebar = false
        first.workspaceShowsInspector = false
        let second = try model(root, suite: suite)
        #expect(!second.workspaceShowsSidebar && !second.workspaceShowsInspector)
        let actions = MenuActions.wired(to: second, host: .window)
        actions.setShowsSidebar(true)
        #expect(second.workspaceShowsSidebar && !second.workspaceShowsInspector)
    }

    @Test func theViewMenuSettingsAreKeptBetweenLaunches() throws {
        let root = try library()
        let suite = "onehertz-tests-\(UUID().uuidString)"
        let first = try model(root, suite: suite)
        // Fold on, collapse off, timeline on: the settings the window starts with.
        #expect(first.settings.foldsShortClips && !first.settings.collapsesEarlierDays && first.settings.showsDayTimeline)
        let actions = MenuActions.wired(to: first, host: .window)
        actions.setFoldsShortClips(false)
        actions.setCollapsesEarlierDays(true)
        actions.setShowsDayTimeline(false)
        let second = try model(root, suite: suite)
        #expect(!second.settings.foldsShortClips && second.settings.collapsesEarlierDays && !second.settings.showsDayTimeline)
        MenuActions.wired(to: second, host: .window).setFoldsShortClips(true)
        #expect(try model(root, suite: suite).settings.foldsShortClips)
        // The library panel's sections: both open at first, and kept as left.
        #expect(!first.settings.collapsesLibrary && !first.settings.collapsesProjects)
        actions.setCollapsesLibrary(true)
        actions.setCollapsesProjects(true)
        let third = try model(root, suite: suite)
        #expect(third.settings.collapsesLibrary && third.settings.collapsesProjects)
        MenuActions.wired(to: third, host: .window).setCollapsesLibrary(false)
        let fourth = try model(root, suite: suite)
        #expect(!fourth.settings.collapsesLibrary && fourth.settings.collapsesProjects)
    }

    @Test func thePlaybackAccessorNamesNoCopyUntilOneIsMade() throws {
        let model = try model(try library())
        let recording = try #require(model.recordings.first)
        #expect(model.playback(for: recording) == .none)
        #expect(model.exporting(recording) == nil)
    }

    /// A kind the list names but the last refresh found no file for answers "none" from the
    /// table, not from the folder (a view body must not list one).
    @Test func playbackForAKindWithNoFileIsNoneWithoutLookingAtTheFolder() throws {
        let model = try model(try library())
        let real = try #require(model.recordings.first)
        let claimed = Recording(
            folder: real.folder, summary: real.summary, bytes: real.bytes, isInProgress: false,
            playable: [.standard], created: real.created)
        for _ in 0..<3 { #expect(model.playback(for: claimed) == .none) }
    }

    @Test func theModelAndThePanelShareOneSetOfActions() throws {
        let model = try model(try library())
        // Every closure the workspace needs is wired; the defaults are no-ops.
        let wired = MenuActions.wired(to: model, host: .window)
        wired.setPlaySpeed(.x240)
        #expect(model.playSpeed == .x240)
        wired.setLayout(.list)
        #expect(model.clipLayout == .list)
        #expect(model.captureState.phase == .ready && model.captureState.canToggle)
        let idle = MenuActions()
        idle.make(try #require(model.recordings.first), .standard)
        idle.showInFinderToDelete(try #require(model.recordings.first))
        idle.copyPath(try #require(model.recordings.first))
        idle.wantContext(try #require(model.recordings.first))
        idle.setShowsSidebar(false)
        idle.setShowsInspector(false)
    }
}
