import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// The model's queues and publishing on libraries of made-up recordings: nothing here
/// captures the screen or reads the real library.
@MainActor
@Suite struct WorkspacePerfModelTests {
    /// `count` closed recordings with a placeholder master, a summary and a context log;
    /// `copies` of them (the first ones) get a share copy that is a bare index.
    private func library(count: Int, copies: Int = 0) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("onehertz-tests").appendingPathComponent(UUID().uuidString)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        for number in 0..<count {
            let folder = SessionFolder(url: root.appendingPathComponent(String(format: "2026-01-02_03-04-%02d", number)))
            try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
            try Data([0]).write(to: folder.master, options: .withoutOverwriting)
            let summary = ScreenRecorder.Summary(frames: 60, repeatedFrames: 0, droppedFrames: 0, seconds: 60, bytes: 1)
            try encoder.encode(summary).write(to: folder.summary, options: .withoutOverwriting)
            let lines = (0..<60).map { #"{"frame":\#($0),"app":"example.notes","appName":"Notes","idle":0,"title":"Draft \#(number)"}"# }
            try Data(lines.joined(separator: "\n").utf8).write(to: folder.context, options: .withoutOverwriting)
            if number < copies {
                // A top-level `moov` box that holds the words a current share copy carries.
                let payload = Data(ShareExporter.timeAwayMarker.utf8)
                let size = UInt32(8 + payload.count)
                var box = Data([UInt8(size >> 24 & 255), UInt8(size >> 16 & 255), UInt8(size >> 8 & 255), UInt8(size & 255)])
                box.append(Data("moov".utf8))
                box.append(payload)
                try box.write(to: folder.url.appendingPathComponent("share-1080p-60x.mp4"), options: .withoutOverwriting)
            }
        }
        return root
    }

    private func model(_ root: URL) throws -> RecorderModel {
        RecorderModel(
            root: root, defaults: try #require(UserDefaults(suiteName: "onehertz-tests-\(UUID().uuidString)")), alerts: NoAlerts())
    }

    private func wait(for condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(25)) }
    }

    @Test func theClipAskedForLastIsReadFirst() async throws {
        let model = try model(try library(count: 6))
        let recordings = model.recordings
        #expect(recordings.count == 6)
        for recording in recordings { model.want(recording) }
        try await wait { model.pictureReads == 6 }
        #expect(model.pictureReadOrder == recordings.reversed().map(\.id))
    }

    @Test func anUnwantedQueuedClipIsNotRead() async throws {
        let model = try model(try library(count: 6))
        let recordings = model.recordings
        for recording in recordings { model.want(recording) }
        model.unwant(recordings[2])
        model.unwant(recordings[4])
        try await wait { model.pictureReads == 4 }
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.pictureReadOrder == [5, 3, 1, 0].map { recordings[$0].id })
    }

    @Test func aClipWantedAgainAfterUnwantIsRead() async throws {
        let model = try model(try library(count: 3))
        let recordings = model.recordings
        for recording in recordings { model.want(recording) }
        model.unwant(recordings[1])
        model.want(recordings[1])
        try await wait { model.pictureReads == 3 }
        #expect(model.pictureReadOrder == [1, 2, 0].map { recordings[$0].id })
    }

    @Test func anUnwantedClipKeepsItsSearchContextRead() async throws {
        let model = try model(try library(count: 2))
        let recordings = model.recordings
        for recording in recordings { model.wantContext(recording) }
        model.want(recordings[0])
        model.unwant(recordings[0])
        try await wait { recordings.allSatisfy { model.details(for: $0).context != nil } }
        #expect(recordings.allSatisfy { model.details(for: $0).context != nil })
        #expect(model.pictureReads == 0)
    }

    @Test func aSearchPublishesItsContextReadsInBatches() async throws {
        let count = 30
        let model = try model(try library(count: count))
        let recordings = model.recordings
        for recording in recordings { model.wantContext(recording) }
        try await wait { recordings.allSatisfy { model.details(for: $0).context != nil } }
        for (index, recording) in recordings.enumerated() {
            #expect(model.details(for: recording).context?.hasPrefix("Notes") == true, "clip \(index)")
        }
        #expect(model.contextPublishes >= 1)
        #expect(model.contextPublishes <= 6, "\(model.contextPublishes) publishes for \(count) reads")
        #expect(model.pictureReads == 0)
    }

    @Test func aRefreshExaminesEachCopyOnceAndPlaybackStillAnswers() throws {
        let model = try model(try library(count: 3, copies: 2))
        let before = RecordingLibrary.examinedCopies.withLock { $0 }
        model.refresh()
        let examined = RecordingLibrary.examinedCopies.withLock { $0 } - before
        #expect(examined == 2)
        let withCopy = try #require(model.recordings.first { $0.playable.contains(.standard) })
        let playback = model.playback(for: withCopy)
        #expect(playback.kind == .standard)
        #expect(playback.url?.lastPathComponent == "share-1080p-60x.mp4")
        let without = try #require(model.recordings.first { $0.playable.isEmpty })
        #expect(model.playback(for: without) == .none)
    }
}
