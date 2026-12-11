import Foundation

/// The person's projects, kept at the library's top level as `projects.json`, `projects-2.json`
/// and so on, by the same rule as `ClipNotes`: each file is the whole list, the highest number
/// that reads wins, every change is a new file. Clips name a project by id.
public struct ProjectList: Codable, Sendable, Equatable {
    public static let currentVersion = 1
    static let stem = "projects"

    public struct Project: Codable, Sendable, Equatable, Identifiable {
        /// A UUID string, made once; a rename orphans nothing.
        public let id: String
        public var name: String
        public var colour: Colour

        public init(id: String, name: String, colour: Colour) {
            self.id = id
            self.name = name
            self.colour = colour
        }
    }

    public enum Colour: String, Codable, Sendable, CaseIterable {
        case blue, purple, pink, red, orange, green, grey

        public init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            self = Colour(rawValue: raw) ?? .grey
        }
    }

    public var version: Int
    /// In the order made.
    public var projects: [Project]
    public var written: Date

    public init(projects: [Project] = [], written: Date = Date()) {
        self.version = Self.currentVersion
        self.projects = projects
        self.written = written
    }

    /// Trimmed, newlines turned into spaces, at most 60 characters; nil when empty.
    public static func cleaned(name: String) -> String? { NumberedJSON.cleaned(name, limit: 60) }

    public func adding(name: String, colour: Colour, id: String = UUID().uuidString, written: Date = Date()) -> ProjectList? {
        guard let name = Self.cleaned(name: name) else { return nil }
        return ProjectList(projects: projects + [Project(id: id, name: name, colour: colour)], written: written)
    }

    public func renaming(_ id: String, to name: String, written: Date = Date()) -> ProjectList? {
        guard let name = Self.cleaned(name: name), let index = projects.firstIndex(where: { $0.id == id }) else { return nil }
        var next = projects
        next[index].name = name
        return ProjectList(projects: next, written: written)
    }

    public func recolouring(_ id: String, to colour: Colour, written: Date = Date()) -> ProjectList? {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return nil }
        var next = projects
        next[index].colour = colour
        return ProjectList(projects: next, written: written)
    }

    /// Only the list changes; no clip's notes are touched.
    public func removing(_ id: String, written: Date = Date()) -> ProjectList? {
        guard projects.contains(where: { $0.id == id }) else { return nil }
        return ProjectList(projects: projects.filter { $0.id != id }, written: written)
    }

    public func project(_ id: String?) -> Project? {
        guard let id else { return nil }
        return projects.first { $0.id == id }
    }

    public static func fileName(attempt: Int) -> String { NumberedJSON.fileName(stem: stem, attempt: attempt) }

    public static func attempt(ofFileNamed name: String) -> Int? {
        NumberedJSON.attempt(stem: stem, ofFileNamed: name)
    }

    /// Highest first.
    public static func attempts(among names: [String]) -> [Int] { NumberedJSON.attempts(stem: stem, among: names) }

    public struct Stored: Sendable, Equatable {
        public let list: ProjectList
        public let attempt: Int
    }

    /// nil when no file reads or the folder cannot be listed.
    public static func read(in root: URL) -> Stored? {
        guard let names = NumberedJSON.names(in: root) else { return nil }
        return read(in: root, attempts: attempts(among: names))
    }

    public static func read(in root: URL, attempts: [Int]) -> Stored? {
        NumberedJSON.read(ProjectList.self, stem: stem, in: root, attempts: attempts) {
            $0.version == currentVersion
        }.map { Stored(list: $0.value, attempt: $0.attempt) }
    }

    @discardableResult
    public func writeNew(in root: URL) throws -> Int {
        try NumberedJSON.writeNew(self, stem: Self.stem, in: root)
    }
}
