import Observation
import OneHertzCore
import SwiftUI

/// Who is playing a movie in the window. At most one: a clip card or the inspector. A new
/// claim takes the place of the old one, and whoever lost it stops (a card lets go of its
/// player, the inspector pauses). Pure value, so the rule can be tested without a view.
struct PlaybackFocusState: Equatable {
    enum Owner: Hashable {
        case card(Recording.ID)
        case inspector
    }

    private(set) var owner: Owner?
    /// Goes up with every claim, so a claim made again by the same owner is a new one.
    private(set) var token = 0

    mutating func claim(_ new: Owner) {
        owner = new
        token += 1
    }

    /// Gives it up, but only if it is still this owner's.
    mutating func release(_ old: Owner) {
        if owner == old { owner = nil }
    }

    /// Nobody plays: a filter, a sort or a layout change.
    mutating func stopCards() {
        if case .card? = owner { owner = nil }
    }

    func holds(_ candidate: Owner) -> Bool { owner == candidate }
}

/// The window's one `PlaybackFocusState`, handed to the clips and the inspector (the pane
/// takes it as a parameter; the inspector reads it from the environment).
@MainActor
@Observable
final class PlaybackFocus {
    /// Whether one owner holds the focus. A view reads only its own, so a claim redraws the
    /// one card that gains it and the one that loses it, not every card on screen.
    @MainActor
    @Observable
    final class Held {
        fileprivate(set) var value: Bool
        init(_ value: Bool) { self.value = value }
    }

    /// Not observed itself: views read `held(_:)`, which changes only for the owners a claim
    /// or a release touches.
    @ObservationIgnored private(set) var state = PlaybackFocusState()
    @ObservationIgnored private var flags: [PlaybackFocusState.Owner: Held] = [:]
    /// When a card's round button was last pressed. The card under it reads this so the
    /// second press of a quick pair is not also taken as a double-click on the card, which
    /// would open the copy in another player. Not observed: no view redraws for it.
    @ObservationIgnored private var lastButtonPress = Date.distantPast

    func noteButtonPress(at now: Date = Date()) { lastButtonPress = now }
    func buttonWasJustPressed(at now: Date = Date()) -> Bool { now.timeIntervalSince(lastButtonPress) < 0.6 }

    nonisolated init() {}

    func claim(_ owner: PlaybackFocusState.Owner) { change { $0.claim(owner) } }
    func release(_ owner: PlaybackFocusState.Owner) { change { $0.release(owner) } }
    func stopCards() { change { $0.stopCards() } }

    /// What a view reads: true while `owner` holds the focus. Only that owner's flag is read.
    func holds(_ owner: PlaybackFocusState.Owner) -> Bool { flag(owner).value }

    private func flag(_ owner: PlaybackFocusState.Owner) -> Held {
        if let held = flags[owner] { return held }
        let held = Held(state.holds(owner))
        flags[owner] = held
        return held
    }

    /// Applies a change, then sets the flag of the owner that lost the focus and of the one
    /// that gained it: no other flag is written.
    private func change(_ apply: (inout PlaybackFocusState) -> Void) {
        let before = state.owner
        apply(&state)
        let after = state.owner
        guard before != after else { return }
        if let before { flags[before]?.value = false }
        if let after { flag(after).value = true }
    }
}

/// What the round button on a clip's picture does.
enum CardPlayMode: Equatable {
    /// A recording in progress, or a copy being made: no button action.
    case none
    /// No share copy yet: the button makes one.
    case make
    /// Plays this share copy in the picture.
    case play(RecordingLibrary.Copy.Kind)

    static func mode(for clip: Clip, playableKind kind: RecordingLibrary.Copy.Kind?) -> CardPlayMode {
        if clip.recording.isInProgress || clip.export != nil { return .none }
        if let kind { return .play(kind) }
        return .make
    }

    /// For the labels: the copy the model would pick for this clip at this speed.
    static func mode(for clip: Clip, speed: ShareExporter.Speed) -> CardPlayMode {
        mode(for: clip, playableKind: ClipPlayback.choose(from: clip.recording.playable, speed: speed))
    }

    /// "play button: plays the 60× copy here".
    func label(speed: ShareExporter.Speed) -> String? {
        switch self {
        case .none: nil
        case .make: "play button: makes the \(WorkspaceText.speedName(speed)) copy; play it here when it is ready"
        case .play(.share(let made, _)): "play button: plays the \(WorkspaceText.speedName(made)) copy here; pause while the pointer is over the card; progress line along the bottom"
        case .play: nil
        }
    }
}
