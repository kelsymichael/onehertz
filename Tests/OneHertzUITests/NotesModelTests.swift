import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

/// What the model does with a person's notes and projects, on a library of two made-up
/// recordings in a new folder under the temporary directory.
@MainActor
@Suite struct NotesModelTests {
    private func library() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("onehertz-tests").appendingPathComponent(UUID().uuidString)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        for name in ["2026-01-02_03-04-05", "2026-01-02_04-04-05"] {
            let folder = SessionFolder(url: root.appendingPathComponent(name))
            try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
            try Data([0]).write(to: folder.master, options: .withoutOverwriting)
            let summary = ScreenRecorder.Summary(frames: 60, repeatedFrames: 0, droppedFrames: 0, seconds: 60, bytes: 1)
            try encoder.encode(summary).write(to: folder.summary, options: .withoutOverwriting)
        }
        return root
    }

    private func model(_ root: URL) throws -> RecorderModel {
        let suite = "onehertz-tests-\(UUID().uuidString)"
        return RecorderModel(root: root, defaults: try #require(UserDefaults(suiteName: suite)), alerts: NoAlerts())
    }

    private func files(_ folder: URL, _ stem: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix(stem) }.sorted()
    }

    @Test func eachChangeIsANewNotesFileAndTheListFollows() throws {
        let root = try library()
        let model = try model(root)
        let first = try #require(model.recordings.first)
        #expect(first.notes == nil)

        model.setTitle(first, "  Menu bar pass  ")
        #expect(model.recordings.first?.notes?.title == "Menu bar pass")
        model.setFavorite([first], true)
        let noted = try #require(model.recordings.first?.notes)
        #expect(noted.title == "Menu bar pass")
        #expect(noted.favorite)
        #expect(try files(first.folder.url, "notes") == ["notes-2.json", "notes.json"])

        // The same again writes nothing.
        model.setFavorite([first], true)
        model.setTitle(first, "Menu bar pass")
        #expect(try files(first.folder.url, "notes").count == 2)

        // An emptied title goes back to the automatic one and keeps the rest.
        model.setTitle(first, "   ")
        #expect(model.recordings.first?.notes?.title == nil)
        #expect(model.recordings.first?.notes?.favorite == true)
        #expect(model.notesFailure == nil)
    }

    @Test func severalClipsAreMarkedAtOnceAndOnlyTheChangedOnesAreWritten() throws {
        let root = try library()
        let model = try model(root)
        #expect(model.recordings.count == 2)
        model.setFavorite([model.recordings[0]], true)
        model.setFavorite(model.recordings, true)
        #expect(model.recordings.allSatisfy { $0.notes?.favorite == true })
        #expect(try files(model.recordings[0].folder.url, "notes") == ["notes.json"])
        #expect(try files(model.recordings[1].folder.url, "notes") == ["notes.json"])
    }

    @Test func projectsAreKeptAtTheTopOfTheLibraryAndARemovedOneLeavesItsClipsReadable() throws {
        let root = try library()
        let model = try model(root)
        #expect(model.projects.projects.isEmpty)
        #expect(model.newProject(named: "   ", colour: .blue) == nil)
        let id = try #require(model.newProject(named: "Menu bar", colour: .green))
        #expect(model.projects.project(id)?.name == "Menu bar")

        model.setProject(model.recordings, id)
        #expect(model.recordings.allSatisfy { $0.notes?.project == id })
        model.renameProject(id, to: "Menu bar item")
        #expect(model.projects.project(id)?.name == "Menu bar item")
        #expect(model.recordings.allSatisfy { $0.notes?.project == id })

        model.removeProject(id)
        #expect(model.projects.projects.isEmpty)
        #expect(model.recordings.allSatisfy { $0.notes?.project == id })
        #expect(try files(root, "projects") == ["projects-2.json", "projects-3.json", "projects.json"])

        // The files, not the model's memory: a second model reads the same.
        let again = try self.model(root)
        #expect(again.projects.projects.isEmpty)
        #expect(again.recordings.allSatisfy { $0.notes?.project == id })
        // Projects and notes never make a recording out of the top-level files.
        #expect(again.recordings.count == 2)
    }
}
