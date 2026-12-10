import Foundation
import Testing
@testable import OneHertzCore

/// An eight-byte movie that is only a `moov` box: enough for `isComplete(movie:)`.
private func fakeMovie(at url: URL) throws {
    try Data([0, 0, 0, 8] + Array("moov".utf8)).write(to: url, options: .withoutOverwriting)
}

private func sessionsRoot() throws -> (root: URL, sessions: URL) {
    let root = try Fixtures.newFolder()
    let sessions = RecordingLibrary.sessionsFolder(in: root)
    try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
    return (root, sessions)
}

private let sampleRecord = SessionRecord(
    sources: ["2026-01-02_09-05-12", "2026-01-02_10-00-00"], speed: 120, height: 1080,
    made: Date(timeIntervalSince1970: 1_800_000_000), videoSeconds: 61.5, recordedSeconds: 7200)

@Test func aSessionSidecarSitsBesideItsMovieWithAJsonName() {
    let movie = URL(fileURLWithPath: "/x/Sessions/session-a-2-clips-1080p-60x-2.mp4")
    #expect(SessionRecord.sidecarURL(for: movie).lastPathComponent == "session-a-2-clips-1080p-60x-2.json")
}

@Test func aSessionSidecarRoundTripsAndNeverOverwrites() throws {
    let (_, sessions) = try sessionsRoot()
    let movie = sessions.appendingPathComponent("session-a-2-clips-1080p-120x.mp4")
    try fakeMovie(at: movie)
    let written = try sampleRecord.writeNew(beside: movie)
    #expect(written == SessionRecord.sidecarURL(for: movie))
    #expect(SessionRecord.read(beside: movie) == sampleRecord)
    let text = try String(contentsOf: written, encoding: .utf8)
    #expect(text.contains("2026-01-02_09-05-12"))
    #expect(!text.contains("/"))   // folder names, never paths
    var other = sampleRecord
    other.speed = 60
    #expect(throws: OneHertzError.self) { try other.writeNew(beside: movie) }
    #expect(SessionRecord.read(beside: movie) == sampleRecord)
}

@Test func theListingShowsASessionWithAndWithoutASidecar() throws {
    let (root, sessions) = try sessionsRoot()
    let withSidecar = sessions.appendingPathComponent(
        RecordingLibrary.sessionName(first: "2026-01-02_09-05-12", clips: 2, speed: .x120, height: 1080))
    let without = sessions.appendingPathComponent(
        RecordingLibrary.sessionName(first: "2025-12-31_08-00-00", clips: 3, speed: .x60, height: 720))
    try fakeMovie(at: withSidecar)
    try fakeMovie(at: without)
    try sampleRecord.writeNew(beside: withSidecar)

    let listed = RecordingLibrary.sessions(in: root)
    #expect(listed.count == 2)
    let known = try #require(listed.first { $0.url.lastPathComponent == withSidecar.lastPathComponent })
    #expect(known.record == sampleRecord)
    #expect(known.firstSource == "2026-01-02_09-05-12")
    #expect(known.clipCount == 2 && known.speed == 120 && known.bytes == 8)
    let old = try #require(listed.first { $0.url.lastPathComponent == without.lastPathComponent })
    #expect(old.record == nil)
    #expect(old.firstSource == "2025-12-31_08-00-00")
    #expect(old.clipCount == 3 && old.speed == 60 && old.nameFacts.height == 720)
    // Newest first: the sidecar's date is in 2027, ahead of the other file's modification time.
    #expect(listed.first?.url.lastPathComponent == withSidecar.lastPathComponent)
    // Never listed as a recording.
    #expect(RecordingLibrary.recordings(in: root, limit: .max).isEmpty)
}

@Test func theListingSkipsUnfinishedAndUnreadableFilesAndAMissingFolder() throws {
    let (root, sessions) = try sessionsRoot()
    // A cut-off movie (no index), a junk name, a sidecar alone, a folder named like a session.
    try Data("junk".utf8).write(to: sessions.appendingPathComponent("session-a-2-clips-1080p-60x.mp4"), options: .withoutOverwriting)
    try fakeMovie(at: sessions.appendingPathComponent("notes.mp4"))
    try Data("{}".utf8).write(to: sessions.appendingPathComponent("session-b-2-clips-1080p-60x.json"), options: .withoutOverwriting)
    try FileManager.default.createDirectory(
        at: sessions.appendingPathComponent("session-c-2-clips-1080p-60x.mp4"), withIntermediateDirectories: true)
    #expect(RecordingLibrary.sessions(in: root).isEmpty)
    #expect(RecordingLibrary.sessions(in: try Fixtures.newFolder()).isEmpty)
    // A sidecar that does not decode leaves the movie listed from its name.
    let movie = sessions.appendingPathComponent("session-d-2-clips-1080p-60x.mp4")
    try fakeMovie(at: movie)
    try Data("not json".utf8).write(to: SessionRecord.sidecarURL(for: movie), options: .withoutOverwriting)
    let listed = RecordingLibrary.sessions(in: root)
    #expect(listed.count == 1 && listed[0].record == nil && listed[0].firstSource == "d")
}
