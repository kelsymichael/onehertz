import CoreGraphics
import OneHertzCore
import SwiftUI

/// What the panel works out from the library (clips, day sections, the filter, what is
/// visible, the summary, the sidebar's `UsageStats`), kept until one of its inputs changes.
///
/// The panel's body runs for a selection, a hover, Preferences opening, a playing state:
/// none of them touches these inputs, so none of them costs a pass over every recording.
/// The key is made from values read cheaply (one `details` and one `exporting` answer per
/// recording, which also keeps the body subscribed to the model's observed state); the
/// expensive step (sort, one `Clip` each, sections, filter) runs only on a different key.
@MainActor
package final class WorkspaceDerivedCache {
    /// What a clip shows of the model's answers, by value: a picture by identity.
    struct ClipStamp: Equatable {
        var picture: ObjectIdentifier?
        var context: String?
        var displayName: String?
        var apps: [String]
        var hands: Hands?
        var exportKind: RecordingLibrary.Copy.Kind?
        var exportFraction: Double?

        init(details: ClipDetails, export: (kind: RecordingLibrary.Copy.Kind, fraction: Double)?) {
            picture = details.picture.map(ObjectIdentifier.init)
            context = details.context
            displayName = details.displayName
            apps = details.apps
            hands = details.hands
            exportKind = export?.kind
            exportFraction = export?.fraction
        }
    }

    /// Every input of the derived step. The day, not the moment: "Today" turns at midnight.
    struct Key: Equatable {
        var recordings: [Recording]
        var clips: [ClipStamp]
        var sort: ClipSort
        var primary: RecordingLibrary.Copy.Kind
        var query: String
        var filters: ClipFilters
        var unfolded: Set<Date>
        var day: Date
        var calendar: Calendar
        var drawsLivePicture: Bool
        /// The made one-video files, which the rows at the head of a day come from.
        var sessions: [SessionCopy] = []
        /// Whether a day's brief clips fold into one line: decided when the sections are made.
        var foldsShort = true
        /// What the library panel lists: Favorites narrows in the filter pass, as a chip does.
        var scope = LibraryScope.all
        /// The list layout: its table has a row for every clip, the folded ones too, so all
        /// of them can be selected.
        var listsEveryClip = false
    }

    struct Value {
        var sections: [ClipSection]
        var visible: [Clip]
        var summary: String?
        var visibleIDs: [Recording.ID]
        var sectionIDs: [[Recording.ID]]
        /// The sessions under each day heading (the day's start), after the filter.
        var sessionRows: [Date: [SessionCopy]] = [:]
    }

    /// How many times the expensive step ran, and how many times `UsageStats` was built.
    package private(set) var derives = 0
    package private(set) var statsBuilds = 0

    /// The unfiltered sections and each clip's search text, made once per base key (the key
    /// less query, chips and unfolded days): a keystroke matches terms against ready strings.
    final class Base {
        let sections: [ClipSection]
        private var texts: [Recording.ID: String]?

        init(sections: [ClipSection]) { self.sections = sections }

        func haystack(_ clip: Clip) -> String {
            if texts == nil {
                var made: [Recording.ID: String] = [:]
                for section in sections { for clip in section.clips { made[clip.recording.id] = WorkspaceSearch.haystack(clip) } }
                texts = made
            }
            return texts?[clip.recording.id] ?? WorkspaceSearch.haystack(clip)
        }
    }

    /// How many times the unfiltered list was made (not by a keystroke or an unfolding).
    package private(set) var bases = 0
    private var baseKey: Key?
    private var base: Base?

    func base(for key: Key, make: () -> Base) -> Base {
        var plain = key
        plain.query = ""
        plain.filters = ClipFilters()
        plain.unfolded = []
        plain.scope = .all
        plain.listsEveryClip = false
        if let base, baseKey == plain { return base }
        bases += 1
        let made = make()
        baseKey = plain
        base = made
        return made
    }

    private var key: Key?
    private var value: Value?
    private var statsInputs: StatsInputs?
    private var statsValue: UsageStats?

    private struct StatsInputs: Equatable {
        var recordings: [Recording]
        var day: Date
        var calendar: Calendar
    }

    nonisolated package init() {}

    static func key(
        recordings: [Recording], details: (Recording) -> ClipDetails,
        exporting: (Recording) -> (kind: RecordingLibrary.Copy.Kind, fraction: Double)?,
        sort: ClipSort, primary: RecordingLibrary.Copy.Kind, query: String, filters: ClipFilters = ClipFilters(),
        unfolded: Set<Date>, now: Date, calendar: Calendar, drawsLivePicture: Bool, sessions: [SessionCopy] = [],
        foldsShort: Bool = true, scope: LibraryScope = .all, listsEveryClip: Bool = false
    ) -> Key {
        Key(
            recordings: recordings,
            clips: recordings.map { ClipStamp(details: details($0), export: exporting($0)) },
            sort: sort, primary: primary, query: query, filters: filters, unfolded: unfolded,
            day: calendar.startOfDay(for: now), calendar: calendar, drawsLivePicture: drawsLivePicture, sessions: sessions,
            foldsShort: foldsShort, scope: scope, listsEveryClip: listsEveryClip)
    }

    /// The cached value for `key`, or `make()`'s, kept.
    func value(for key: Key, make: () -> Value) -> Value {
        if let value, self.key == key { return value }
        derives += 1
        let made = make()
        self.key = key
        value = made
        return made
    }

    /// The sidebar's totals: for the recordings and the day, nothing else.
    func stats(recordings: [Recording], now: Date, calendar: Calendar) -> UsageStats {
        let inputs = StatsInputs(recordings: recordings, day: calendar.startOfDay(for: now), calendar: calendar)
        if let statsValue, statsInputs == inputs { return statsValue }
        statsBuilds += 1
        let made = UsageStats(recordings: recordings, now: now, calendar: calendar)
        statsInputs = inputs
        statsValue = made
        return made
    }
}
