/// What the "more copies" menu on a recording row offers, as plain values: the same
/// description draws the menu and prints as text, so a tool can check it without opening it.
public struct CopyMenu: Sendable, Equatable {
    public struct Item: Sendable, Equatable {
        /// What a person reads, named for how long the copy plays: "37 s · 60×".
        public let title: String
        public let kind: RecordingLibrary.Copy.Kind
    }

    public struct Section: Sendable, Equatable {
        public let title: String
        public let items: [Item]
    }

    public let sections: [Section]

    /// `masterFrames` is the frame count of the master. A recording that was not closed
    /// cleanly has none, and its items carry the bare names ("60×"). Share copies leave out
    /// `away`.
    public init(masterFrames: Int?, away: TimeAway? = nil) {
        func item(_ kind: RecordingLibrary.Copy.Kind, _ name: String) -> Item {
            let length = masterFrames.map { RecordingLibrary.lengthLabel(seconds: kind.seconds(masterFrames: $0, away: away)) }
            return Item(title: length.map { "\($0) · \(name)" } ?? name, kind: kind)
        }
        sections = [
            Section(
                title: "Share (1080p, small)",
                items: ShareExporter.Speed.allCases.map { item(.share(speed: $0, height: 1080), "\($0.rawValue)×") }),
            Section(
                title: "Original (full size)",
                items: [60, 120].map { item(.original(framesPerSecond: $0), "Original (\($0) fps)") }),
        ]
    }

    /// One line per section title and item, items indented.
    public var text: String {
        sections.map { section in
            ([section.title] + section.items.map { "  " + $0.title }).joined(separator: "\n")
        }.joined(separator: "\n")
    }
}
