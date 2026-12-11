import Foundation

/// The numbering and reading shared by the person's own files (`notes.json`, `projects.json`):
/// each file is the whole state, a change is a new file with the next number, and the highest
/// number that reads wins. Nothing here deletes or overwrites.
enum NumberedJSON {
    /// "<stem>.json" for attempt 1, "<stem>-<n>.json" after.
    static func fileName(stem: String, attempt: Int) -> String {
        attempt <= 1 ? "\(stem).json" : "\(stem)-\(attempt).json"
    }

    /// The attempt a file name stands for; exact names only.
    static func attempt(stem: String, ofFileNamed name: String) -> Int? {
        if name == "\(stem).json" { return 1 }
        let prefix = "\(stem)-"
        let suffix = ".json"
        guard name.hasPrefix(prefix), name.hasSuffix(suffix),
              name.count > prefix.count + suffix.count else { return nil }
        let digits = name.dropFirst(prefix.count).dropLast(suffix.count)
        guard digits.allSatisfy({ $0 >= "0" && $0 <= "9" }), digits.first != "0",
              let number = Int(digits), number >= 2 else { return nil }
        return number
    }

    /// Attempts among `names`, highest first.
    static func attempts(stem: String, among names: [String]) -> [Int] {
        Array(Set(names.compactMap { attempt(stem: stem, ofFileNamed: $0) })).sorted(by: >)
    }

    static func names(in folder: URL) -> [String]? {
        try? FileManager.default.contentsOfDirectory(atPath: folder.path)
    }

    /// The highest attempt that reads, trying the next lower one when a file does not.
    static func read<Value: Decodable>(
        _ type: Value.Type, stem: String, in folder: URL, attempts: [Int], accepts: (Value) -> Bool
    ) -> (value: Value, attempt: Int)? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        for attempt in attempts.sorted(by: >) {
            let url = folder.appendingPathComponent(fileName(stem: stem, attempt: attempt))
            guard let data = try? Data(contentsOf: url),
                  let value = try? decoder.decode(Value.self, from: data), accepts(value) else { continue }
            return (value, attempt)
        }
        return nil
    }

    /// Writes `value` at one past the highest name present, readable or not.
    static func writeNew<Value: Encodable>(_ value: Value, stem: String, in folder: URL) throws -> Int {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let attempt = (attempts(stem: stem, among: names).first ?? 0) + 1
        let url = folder.appendingPathComponent(fileName(stem: stem, attempt: attempt))
        guard !FileManager.default.fileExists(atPath: url.path) else { throw OneHertzError.outputExists(url.path) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(value).write(to: url, options: .withoutOverwriting)
        return attempt
    }

    /// Trimmed, each newline turned into a space, at most `limit` characters; nil when empty.
    static func cleaned(_ text: String?, limit: Int) -> String? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let flat = String(trimmed.map { $0.isNewline ? " " : $0 })
        let cut = String(flat.prefix(limit)).trimmingCharacters(in: .whitespaces)
        return cut.isEmpty ? nil : cut
    }
}

/// What a person noted about one recording, kept in the recording's folder as `notes.json`,
/// then `notes-2.json`, `notes-3.json`: each file is the whole state, the highest number that
/// reads wins, and every change is a new file. It stays on this Mac.
public struct ClipNotes: Codable, Sendable, Equatable {
    public static let currentVersion = 1
    static let stem = "notes"

    public var version: Int
    /// The person's own title; nil means the automatic one.
    public var title: String?
    public var favorite: Bool
    /// A `ProjectList.Project` id.
    public var project: String?
    public var written: Date

    public init(title: String? = nil, favorite: Bool = false, project: String? = nil, written: Date = Date()) {
        self.version = Self.currentVersion
        self.title = Self.cleaned(title: title)
        self.favorite = favorite
        self.project = project
        self.written = written
    }

    private enum CodingKeys: String, CodingKey { case version, title, favorite = "keeper", project, written }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.version = try values.decode(Int.self, forKey: .version)
        self.title = try values.decodeIfPresent(String.self, forKey: .title)
        self.favorite = try values.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
        self.project = try values.decodeIfPresent(String.self, forKey: .project)
        self.written = try values.decode(Date.self, forKey: .written)
    }

    /// No title, not a favorite, no project.
    public var isEmpty: Bool { title == nil && !favorite && project == nil }

    public static func cleaned(title: String?) -> String? { NumberedJSON.cleaned(title, limit: 200) }

    public static func fileName(attempt: Int) -> String { NumberedJSON.fileName(stem: stem, attempt: attempt) }

    public static func attempt(ofFileNamed name: String) -> Int? {
        NumberedJSON.attempt(stem: stem, ofFileNamed: name)
    }

    /// Highest first.
    public static func attempts(among names: [String]) -> [Int] { NumberedJSON.attempts(stem: stem, among: names) }

    public struct Stored: Sendable, Equatable {
        public let notes: ClipNotes
        public let attempt: Int
    }

    /// nil when no file reads or the folder cannot be listed.
    public static func read(in folder: URL) -> Stored? {
        guard let names = NumberedJSON.names(in: folder) else { return nil }
        return read(in: folder, attempts: attempts(among: names))
    }

    /// The same, for a caller that has already listed the folder.
    public static func read(in folder: URL, attempts: [Int]) -> Stored? {
        NumberedJSON.read(ClipNotes.self, stem: stem, in: folder, attempts: attempts) {
            $0.version == currentVersion
        }.map { Stored(notes: $0.value, attempt: $0.attempt) }
    }

    /// Writes a new file one number past the highest name there; an existing path throws.
    @discardableResult
    public func writeNew(in folder: URL) throws -> Int {
        try NumberedJSON.writeNew(self, stem: Self.stem, in: folder)
    }
}
