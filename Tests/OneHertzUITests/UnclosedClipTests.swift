import AVFoundation
import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// A recording the app never closed shows its length in the list like any other.
@MainActor
@Suite struct UnclosedClipTests {
    /// A library holding one recording of `frames` seconds that was never finished, last
    /// written a minute ago.
    static func libraryWithAnUnclosedRecording(frames: Int = 23) async throws -> (root: URL, folder: SessionFolder) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("onehertz-tests").appendingPathComponent(UUID().uuidString)
        let folder = SessionFolder(url: root.appendingPathComponent("2026-01-02_03-04-05"))
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        let profile = MasterProfile.best(width: 640, height: 360)
        // Written elsewhere and copied in once the writer has gone quiet: a master with a
        // live writer behind it keeps changing, and reading one hung CI.
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("onehertz-tests").appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let live = scratch.appendingPathComponent("master.mov")
        let writer = try MasterWriter(url: live, settings: .init(width: 640, height: 360, profile: profile))
        for index in 0..<frames {
            var created: CVPixelBuffer?
            CVPixelBufferCreate(nil, 640, 360, profile.pixelFormat, [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &created)
            let buffer = try #require(created)
            var appended = false
            for _ in 0..<2000 where !appended {
                nonisolated(unsafe) let frame = buffer
                appended = try writer.append(frame, at: CMTime(value: CMTimeValue(index), timescale: 1))
                if !appended { try await Task.sleep(for: .milliseconds(2)) }
            }
        }
        // What a quit mid-recording leaves: the fragments on disk so far. The writer puts
        // them there on its own threads; wait for them before copying.
        func bytes() -> Int { (try? FileManager.default.attributesOfItem(atPath: live.path)[.size] as? Int) ?? 0 }
        var settled = 0
        var last = -1
        for _ in 0..<200 where settled < 5 {
            try await Task.sleep(for: .milliseconds(50))
            settled = bytes() == last && last > 1000 ? settled + 1 : 0
            last = bytes()
        }
        try #require(settled >= 5)
        try Data(contentsOf: live).write(to: folder.master, options: .withoutOverwriting)
        try await writer.finish()
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-60)], ofItemAtPath: folder.master.path)
        return (root, folder)
    }

    /// Listed within ten seconds of its last write, a cut-off recording looks like one
    /// still being made. It must be looked at again, or it never gets its length.
    @Test func aRecordingThatLookedLiveAtLaunchIsLookedAtAgain() async throws {
        let (root, folder) = try await Self.libraryWithAnUnclosedRecording()
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-8.5)], ofItemAtPath: folder.master.path)
        let defaults = try #require(UserDefaults(suiteName: "onehertz-tests-\(UUID().uuidString)"))
        let model = RecorderModel(root: root, defaults: defaults, alerts: NoAlerts())
        #expect(model.recordings.first?.isInProgress == true)
        for _ in 0..<100 where model.recordings.first?.summary == nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(model.recordings.first?.isInProgress == false)
        #expect((model.recordings.first?.summary?.frames ?? 0) >= 16)
    }

    /// A card in view while its recording runs asks once, and is not drawn again when the
    /// recording closes: the picture and context must follow without it leaving the screen.
    @Test func aClipWantedWhileLiveIsReadOnceItIsClosed() async throws {
        let (root, folder) = try await Self.libraryWithAnUnclosedRecording()
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-8.5)], ofItemAtPath: folder.master.path)
        let defaults = try #require(UserDefaults(suiteName: "onehertz-tests-\(UUID().uuidString)"))
        let model = RecorderModel(root: root, defaults: defaults, alerts: NoAlerts())
        let live = try #require(model.recordings.first)
        #expect(live.isInProgress)
        model.want(live)
        #expect(model.pictureReads == 0)
        for _ in 0..<100 where model.details(for: live).picture == nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        let closed = try #require(model.recordings.first)
        #expect(!closed.isInProgress)
        #expect(model.details(for: closed).picture != nil)
        #expect(model.pictureReads == 1)
    }

    @Test func anUnclosedRecordingGetsALengthInTheList() async throws {
        let (root, _) = try await Self.libraryWithAnUnclosedRecording()
        let defaults = try #require(UserDefaults(suiteName: "onehertz-tests-\(UUID().uuidString)"))
        let model = RecorderModel(root: root, defaults: defaults, alerts: NoAlerts())
        for _ in 0..<100 where model.recordings.first?.summary == nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        let recording = try #require(model.recordings.first)
        #expect((recording.summary?.frames ?? 0) >= 16)
        let clip = Clip(recording: recording)
        #expect(clip.playLength == "1 s")
        #expect(clip.lengthHelp.contains("Not closed cleanly"))
    }
}
