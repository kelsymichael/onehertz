import Foundation
import Testing
@testable import OneHertzCore

private let when = Date(timeIntervalSince1970: 1_800_000_000)

private func put(_ text: String, _ name: String, in folder: URL) throws {
    try Data(text.utf8).write(to: folder.appendingPathComponent(name), options: .withoutOverwriting)
}

@Test func notesFileNamesParseBothWaysAndRejectOthers() {
    #expect(ClipNotes.fileName(attempt: 1) == "notes.json")
    #expect(ClipNotes.fileName(attempt: 2) == "notes-2.json")
    #expect(ClipNotes.attempt(ofFileNamed: "notes.json") == 1)
    #expect(ClipNotes.attempt(ofFileNamed: "notes-2.json") == 2)
    #expect(ClipNotes.attempt(ofFileNamed: "notes-12.json") == 12)
    for bad in ["notes-1.json", "notes-0.json", "notes-02.json", "notes-x.json", "notes-.json",
                "notes.json.tmp", "notes-2.json.tmp", "xnotes.json", "projects.json", "notes-+3.json"] {
        #expect(ClipNotes.attempt(ofFileNamed: bad) == nil, "\(bad)")
    }
    #expect(ClipNotes.attempts(among: ["notes-2.json", "summary.json", "notes.json", "notes-10.json", "notes-1.json"]) == [10, 2, 1])
}

@Test func notesRoundTripAndTheHighestNumberWins() throws {
    let folder = try Fixtures.newFolder()
    #expect(ClipNotes.read(in: folder) == nil)
    let first = ClipNotes(title: "Logo pass", favorite: true, project: "p1", written: when)
    #expect(try first.writeNew(in: folder) == 1)
    #expect(ClipNotes.read(in: folder) == ClipNotes.Stored(notes: first, attempt: 1))
    let second = ClipNotes(title: nil, favorite: false, project: nil, written: when + 5)
    #expect(second.isEmpty)
    #expect(try second.writeNew(in: folder) == 2)
    #expect(ClipNotes.read(in: folder)?.notes == second)
    #expect(ClipNotes.read(in: folder)?.attempt == 2)
}

@Test func anUnreadableOrNewerHighestNotesFileFallsBackAndTheNextWriteTakesTheNextNumber() throws {
    let folder = try Fixtures.newFolder()
    let good = ClipNotes(title: "Good", written: when)
    try good.writeNew(in: folder)
    try put("not json", "notes-2.json", in: folder)
    #expect(ClipNotes.read(in: folder)?.attempt == 1)
    try put(#"{"version":2,"keeper":true,"written":"2027-01-01T00:00:00Z"}"#, "notes-3.json", in: folder)
    #expect(ClipNotes.read(in: folder) == ClipNotes.Stored(notes: good, attempt: 1))
    #expect(try ClipNotes(title: "After", written: when).writeNew(in: folder) == 4)
    #expect(ClipNotes.read(in: folder)?.notes.title == "After")
    // A caller that listed the folder already can hand over the attempts.
    #expect(ClipNotes.read(in: folder, attempts: [3, 2, 1])?.attempt == 1)
    #expect(ClipNotes.read(in: folder, attempts: []) == nil)
}

@Test func notesWritesNeverOverwrite() throws {
    let folder = try Fixtures.newFolder()
    try ClipNotes(title: "One", written: when).writeNew(in: folder)
    let one = try Data(contentsOf: folder.appendingPathComponent("notes.json"))
    try ClipNotes(title: "Two", written: when).writeNew(in: folder)
    let two = try Data(contentsOf: folder.appendingPathComponent("notes-2.json"))
    try ClipNotes(title: "Three", written: when).writeNew(in: folder)
    let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    #expect(names == ["notes-2.json", "notes-3.json", "notes.json"])
    #expect(try Data(contentsOf: folder.appendingPathComponent("notes.json")) == one)
    #expect(try Data(contentsOf: folder.appendingPathComponent("notes-2.json")) == two)
}

@Test func aFolderThatCannotBeListedReadsNilAndWritesFail() {
    let missing = URL(fileURLWithPath: "/nonexistent-onehertz-folder")
    #expect(ClipNotes.read(in: missing) == nil)
    #expect(throws: (any Error).self) { try ClipNotes().writeNew(in: missing) }
}

@Test func notesDecodeWithoutTheirOptionalKeys() throws {
    let folder = try Fixtures.newFolder()
    try put(#"{"version":1,"written":"2027-01-01T00:00:00Z"}"#, "notes.json", in: folder)
    let stored = try #require(ClipNotes.read(in: folder))
    #expect(stored.notes.title == nil && stored.notes.project == nil && !stored.notes.favorite)
    #expect(stored.notes.isEmpty)
}

@Test func titlesAreCleaned() {
    #expect(ClipNotes.cleaned(title: "  Hello  ") == "Hello")
    #expect(ClipNotes.cleaned(title: "\n Hello\nthere \n") == "Hello there")
    #expect(ClipNotes.cleaned(title: "a\r\nb") == "a b")
    #expect(ClipNotes.cleaned(title: "   \n ") == nil)
    #expect(ClipNotes.cleaned(title: nil) == nil)
    #expect(ClipNotes.cleaned(title: String(repeating: "x", count: 300))?.count == 200)
    #expect(ClipNotes.cleaned(title: String(repeating: "x", count: 200))?.count == 200)
    #expect(ClipNotes(title: "  Tidy \n").title == "Tidy")
    #expect(ClipNotes(title: "  ").title == nil)
    #expect(!ClipNotes(favorite: true).isEmpty)
    #expect(!ClipNotes(project: "p").isEmpty)
}

@Test func removingAProjectLeavesNotesThatNameItReadable() throws {
    let root = try Fixtures.newFolder()
    let clip = try Fixtures.newFolder()
    let list = try #require(ProjectList().adding(name: "Brand", colour: .blue, id: "p1", written: when))
    try list.writeNew(in: root)
    try ClipNotes(title: "Take", project: "p1", written: when).writeNew(in: clip)
    let removed = try #require(list.removing("p1", written: when + 1))
    try removed.writeNew(in: root)
    let stored = try #require(ClipNotes.read(in: clip))
    #expect(stored.notes.project == "p1")
    #expect(ProjectList.read(in: root)?.list.project(stored.notes.project) == nil)
}
