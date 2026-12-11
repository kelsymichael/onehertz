import Foundation
import Testing
@testable import OneHertzCore

private let moment = Date(timeIntervalSince1970: 1_800_000_000)

private func put(_ text: String, _ name: String, in folder: URL) throws {
    try Data(text.utf8).write(to: folder.appendingPathComponent(name), options: .withoutOverwriting)
}

@Test func projectFileNamesParseBothWaysAndRejectOthers() {
    #expect(ProjectList.fileName(attempt: 1) == "projects.json")
    #expect(ProjectList.fileName(attempt: 3) == "projects-3.json")
    #expect(ProjectList.attempt(ofFileNamed: "projects.json") == 1)
    #expect(ProjectList.attempt(ofFileNamed: "projects-12.json") == 12)
    for bad in ["projects-1.json", "projects-0.json", "projects-02.json", "projects-x.json",
                "projects.json.tmp", "notes.json"] {
        #expect(ProjectList.attempt(ofFileNamed: bad) == nil, "\(bad)")
    }
    #expect(ProjectList.attempts(among: ["projects-2.json", "projects.json", "other"]) == [2, 1])
}

@Test func aProjectListRoundTripsAndTheHighestNumberWins() throws {
    let root = try Fixtures.newFolder()
    #expect(ProjectList.read(in: root) == nil)
    let one = try #require(ProjectList().adding(name: "Alpha", colour: .green, id: "a", written: moment))
    #expect(try one.writeNew(in: root) == 1)
    #expect(ProjectList.read(in: root) == ProjectList.Stored(list: one, attempt: 1))
    let two = try #require(one.adding(name: "Beta", colour: .pink, id: "b", written: moment + 1))
    #expect(try two.writeNew(in: root) == 2)
    #expect(ProjectList.read(in: root)?.list == two)
    #expect(two.projects.map(\.id) == ["a", "b"])
}

@Test func anUnreadableOrNewerHighestProjectFileFallsBack() throws {
    let root = try Fixtures.newFolder()
    let list = try #require(ProjectList().adding(name: "Alpha", colour: .red, id: "a", written: moment))
    try list.writeNew(in: root)
    try put("{", "projects-2.json", in: root)
    try put(#"{"version":2,"projects":[],"written":"2027-01-01T00:00:00Z"}"#, "projects-3.json", in: root)
    #expect(ProjectList.read(in: root) == ProjectList.Stored(list: list, attempt: 1))
    #expect(try list.writeNew(in: root) == 4)
}

@Test func projectWritesNeverOverwrite() throws {
    let root = try Fixtures.newFolder()
    let list = try #require(ProjectList().adding(name: "Alpha", colour: .red, id: "a", written: moment))
    try list.writeNew(in: root)
    let first = try Data(contentsOf: root.appendingPathComponent("projects.json"))
    try list.writeNew(in: root)
    let second = try Data(contentsOf: root.appendingPathComponent("projects-2.json"))
    try list.writeNew(in: root)
    let names = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
    #expect(names == ["projects-2.json", "projects-3.json", "projects.json"])
    #expect(try Data(contentsOf: root.appendingPathComponent("projects.json")) == first)
    #expect(try Data(contentsOf: root.appendingPathComponent("projects-2.json")) == second)
}

@Test func anUnknownColourDecodesAsGrey() throws {
    let root = try Fixtures.newFolder()
    try put(#"{"version":1,"written":"2027-01-01T00:00:00Z","projects":[{"id":"a","name":"Odd","colour":"chartreuse"},{"id":"b","name":"Fine","colour":"pink"}]}"#,
            "projects.json", in: root)
    let list = try #require(ProjectList.read(in: root)).list
    #expect(list.projects.map(\.colour) == [.grey, .pink])
}

@Test func projectNamesAreCleaned() {
    #expect(ProjectList.cleaned(name: "  Brand \n work ") == "Brand   work")
    #expect(ProjectList.cleaned(name: " \n ") == nil)
    #expect(ProjectList.cleaned(name: String(repeating: "n", count: 100))?.count == 60)
    #expect(ProjectList.cleaned(name: String(repeating: "n", count: 60))?.count == 60)
}

@Test func addingRenamingRecolouringAndRemoving() throws {
    let empty = ProjectList()
    #expect(empty.adding(name: "  ", colour: .blue) == nil)
    let a = try #require(empty.adding(name: " Alpha ", colour: .blue, id: "a", written: moment))
    #expect(a.projects == [ProjectList.Project(id: "a", name: "Alpha", colour: .blue)])
    // Duplicate names are allowed; ids differ.
    let b = try #require(a.adding(name: "Alpha", colour: .blue))
    #expect(b.projects.count == 2 && b.projects[0].id != b.projects[1].id)
    #expect(UUID(uuidString: b.projects[1].id) != nil)
    #expect(a.adding(name: "x", colour: .red, id: "z")?.project("z")?.colour == .red)

    let renamed = try #require(a.renaming("a", to: "Gamma", written: moment + 1))
    #expect(renamed.project("a")?.name == "Gamma" && renamed.written == moment + 1)
    #expect(a.renaming("nope", to: "X") == nil)
    #expect(a.renaming("a", to: "  ") == nil)

    let recoloured = try #require(a.recolouring("a", to: .orange))
    #expect(recoloured.project("a")?.colour == .orange)
    #expect(a.recolouring("nope", to: .orange) == nil)

    let removed = try #require(a.removing("a"))
    #expect(removed.projects.isEmpty)
    #expect(a.removing("nope") == nil)
    #expect(a.project(nil) == nil && a.project("zzz") == nil)
    #expect(ProjectList.Colour.allCases.count == 7)
}
