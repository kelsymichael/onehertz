import Foundation
import Testing
@testable import OneHertzCore

/// Handing a frame to a writer must end: taken, refused for good, or given up on.
@Suite struct FeedTests {
    @Test func aFrameIsOfferedAgainUntilItIsTaken() async throws {
        var offers = 0
        try await Feed.append(isWriting: { true }) {
            offers += 1
            return offers == 4
        }
        #expect(offers == 4)
    }

    @Test func aWriterThatNeverTakesTheFrameIsGivenUpOn() async throws {
        let clock = ContinuousClock()
        let start = clock.now
        await #expect(throws: Feed.Stop.stalled(.milliseconds(60))) {
            try await Feed.append(limit: .milliseconds(60), isWriting: { true }) { false }
        }
        // It waited the limit out, and not much longer.
        let waited = clock.now - start
        #expect(waited >= .milliseconds(60) && waited < .seconds(5))
    }

    @Test func aWriterThatStoppedWritingIsNotOfferedTheFrame() async throws {
        var offers = 0
        await #expect(throws: Feed.Stop.notWriting) {
            try await Feed.append(isWriting: { false }) {
                offers += 1
                return true
            }
        }
        #expect(offers == 0)
    }

    @Test func anErrorFromTheWriterComesStraightThrough() async throws {
        await #expect(throws: OneHertzError.self) {
            try await Feed.append(isWriting: { true }) { throw OneHertzError.writerFailed("made up") }
        }
    }

    /// The writers' own waiting `append` has no way out. Copies go through `Feed`.
    @Test func copiesNeverWaitOnAWritersOwnAppend() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/OneHertzCore")
        for name in ["ShareExporter.swift", "Retimer.swift"] {
            let text = try String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8)
            #expect(!text.contains("await receiver.append("), "\(name) waits on the writer's own append")
            #expect(text.contains("Feed.append("))
        }
    }
}
