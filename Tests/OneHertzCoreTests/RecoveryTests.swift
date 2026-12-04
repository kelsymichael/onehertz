import AVFoundation
import Foundation
import Testing
@testable import OneHertzCore

/// A recording the app never closed (it quit mid-recording) and the guard that keeps an
/// Objective-C exception from ending the process.
@Suite struct RecoveryTests {
    /// 23 frames a second apart, never finished: the fragments on disk are all there is.
    private func unclosedRecording() async throws -> SessionFolder {
        let folder = SessionFolder(url: try Fixtures.newFolder())
        try await Fixtures.master(at: (0..<23).map(Double.init), in: folder.url, closed: false)
        let log = (0..<23).map { #"{"frame":\#($0),"repeated":\#($0 % 5 == 4),"idle":0,"keys":0,"clicks":0,"scrolls":0}"# }
        try Data((log.joined(separator: "\n") + "\n").utf8).write(to: folder.context, options: .withoutOverwriting)
        return folder
    }

    @Test func anUnclosedRecordingKeepsItsFragmentsAndGetsItsLengthBack() async throws {
        let folder = try await unclosedRecording()
        #expect(!FileManager.default.fileExists(atPath: folder.summary.path))
        let onDisk = try await Fixtures.samples(of: folder.master).samples

        let summary = try await Recovery.summary(of: folder)
        // Fragments close every five seconds: all but the last few frames are in the file.
        #expect(summary.frames == onDisk.count)
        #expect(summary.frames >= 16 && summary.frames <= 23)
        #expect(summary.seconds == onDisk.last!.time.seconds + 1)
        #expect(summary.repeatedFrames == (0..<summary.frames).filter { $0 % 5 == 4 }.count)
        #expect(summary.interruption == Recovery.interruption)
        // Reading it back wrote nothing.
        #expect(!FileManager.default.fileExists(atPath: folder.summary.path))
    }

    @Test func recoveryWritesOnlyANewSummaryAndNeverTouchesTheMaster() async throws {
        let folder = try await unclosedRecording()
        let before = try Data(contentsOf: folder.master)
        let later = Date().addingTimeInterval(120)

        // A master that changed a moment ago may still be recording.
        await #expect(throws: OneHertzError.self) { try await Recovery.close(folder) }
        #expect(!FileManager.default.fileExists(atPath: folder.summary.path))

        let written = try await Recovery.close(folder, now: later)
        let decoded = try JSONDecoder().decode(ScreenRecorder.Summary.self, from: Data(contentsOf: folder.summary))
        #expect(decoded == written)
        #expect(try Data(contentsOf: folder.master) == before)
        // The library now lists it as a closed recording with a length.
        let listed = try #require(RecordingLibrary.recordings(in: folder.url.deletingLastPathComponent(), limit: .max)
            .first { $0.folder == folder })
        #expect(listed.summary?.frames == written.frames)

        // A second attempt is an error, not an overwrite.
        await #expect(throws: OneHertzError.outputExists(folder.summary.path)) {
            try await Recovery.close(folder, now: later)
        }
        #expect(try Data(contentsOf: folder.summary) == JSONEncoderCheck.encoded(written))
    }

    @Test func aFolderWithNoFramesIsNotRecoverable() async throws {
        let folder = SessionFolder(url: try Fixtures.newFolder())
        try Data("not a movie".utf8).write(to: folder.master, options: .withoutOverwriting)
        await #expect(throws: (any Error).self) { try await Recovery.summary(of: folder) }
    }

    @Test func repeatsAreCountedOnlyAmongFramesThatReachedTheMovie() {
        let log = Data("""
        {"frame":0,"repeated":false}
        {"frame":1,"repeated":true}
        {"frame":1,"repeated":true}
        not json
        {"frame":2}
        {"frame":3,"repeated":true}
        {"frame":4,"repeated":true}
        """.utf8)
        #expect(Recovery.repeatedFrames(context: log, frames: 4) == 2)
        #expect(Recovery.repeatedFrames(context: Data(), frames: 4) == 0)
    }

    // MARK: Guarded

    @Test func anObjectiveCExceptionBecomesASwiftError() {
        #expect(throws: OneHertzError.raised("measuring text", "NSInvalidArgumentException: attempt to insert nil object from objects[0]")) {
            try Guarded.run("measuring text") {
                NSException(name: .invalidArgumentException, reason: "attempt to insert nil object from objects[0]").raise()
            }
        }
    }

    @Test func guardedWorkReturnsItsValueAndRethrowsItsOwnErrors() throws {
        #expect(try Guarded.run("adding") { 2 + 2 } == 4)
        #expect(throws: OneHertzError.invalidFrameRate(7)) {
            try Guarded.run("failing") { throw OneHertzError.invalidFrameRate(7) }
        }
    }

    /// The calls that have raised: making a writer input, and laying out text. Each must sit
    /// under `Guarded`, or an exception there ends the app and a recording with it.
    @Test func callsKnownToRaiseObjectiveCExceptionsRunUnderGuarded() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let walker = FileManager.default.enumerator(at: root.appendingPathComponent("Sources"), includingPropertiesForKeys: nil)
        let files = (walker?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "swift" }
        #expect(files.count > 20)
        var inputs = 0
        for file in files where !file.path.contains("/OneHertzSnapshots/") {
            let text = try String(contentsOf: file, encoding: .utf8)
            for line in text.split(separator: "\n") where line.contains("AVAssetWriter" + "Input(") {
                inputs += 1
                #expect(line.contains("Guarded.run("), "\(file.lastPathComponent): \(line)")
            }
            if text.contains("NSAttributed" + "String(") || text.contains("CTLineCreate" + "WithAttributedString") {
                #expect(text.contains("Guarded.run("), "\(file.lastPathComponent) lays out text outside Guarded")
            }
        }
        #expect(inputs == 3)
    }
}

private enum JSONEncoderCheck {
    /// As `SessionFolder.writeNew` encodes.
    static func encoded(_ summary: ScreenRecorder.Summary) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(summary)
    }
}
