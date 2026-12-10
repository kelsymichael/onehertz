import AVFoundation
import AppKit
import CoreGraphics
import Observation
import OneHertzCore
import SwiftUI

/// The inspector's inline player: it plays a finished share copy (`playback.url`, 60 fps
/// H.264) with a play button, a scrubber and two clocks, and never the 1 frame a second
/// master. With no copy it shows the clip's picture and a button to make one.
///
/// The view reads the file only through `AVPlayer`. A new URL is a new player (`.id(url)`),
/// and the player is let go of when the view goes away.
struct InspectorPlayer: View {
    let picture: CGImage?
    let playback: ClipPlayback
    /// The one global share speed, for the button that makes a copy.
    let speed: ShareExporter.Speed
    /// A copy of this recording is being made.
    let isMaking: Bool
    let make: () -> Void
    /// False for a recording in progress: it has no copy to make yet.
    var canMake = true
    /// The live preview, for this app's own recording in progress. Read only by the picture that
    /// draws it (see `ClipPicture`), never here.
    var live: (@MainActor () -> CGImage?)? = nil
    /// How long the copy plays, from the recording's frames and the copy's speed: the clocks
    /// show it without opening the file.
    var copySeconds: Double?

    func live(_ read: (@MainActor () -> CGImage?)?) -> InspectorPlayer {
        var copy = self
        copy.live = read
        return copy
    }

    func canMake(_ allowed: Bool) -> InspectorPlayer {
        var copy = self
        copy.canMake = allowed
        return copy
    }

    var body: some View {
        if let url = playback.url {
            PlayingCopy(url: url, picture: picture, copySeconds: copySeconds).id(url)
        } else {
            StillPicture(picture: picture, live: live, speed: speed, isMaking: isMaking, canMake: canMake, make: make)
        }
    }

    /// "Make 120× Copy".
    static func makeTitle(_ speed: ShareExporter.Speed) -> String {
        "Make \(WorkspaceText.speedName(speed)) Copy"
    }

    static let makingTitle = "Making copy…"
    static let playTitle = "Play"
    static let pauseTitle = "Pause"
    static let failedTitle = "This copy can't be played."

    static func labels(playback: ClipPlayback, speed: ShareExporter.Speed, isMaking: Bool = false, canMake: Bool = true) -> [String] {
        if playback.canPlay, case .share(let made, _)? = playback.kind {
            return [
                "player: plays the \(WorkspaceText.speedName(made)) copy; \(playTitle) / \(pauseTitle); scrubber; clocks position and length",
            ]
        }
        if isMaking { return ["player: picture; \(makingTitle)"] }
        if !canMake { return ["player: picture only"] }
        return ["player: picture; button: \(makeTitle(speed))"]
    }
}

// MARK: Without a copy

private struct StillPicture: View {
    let picture: CGImage?
    let live: (@MainActor () -> CGImage?)?
    let speed: ShareExporter.Speed
    let isMaking: Bool
    let canMake: Bool
    let make: () -> Void

    var body: some View {
        ZStack {
            ClipPicture(image: picture, live: live)
            if isMaking {
                Color.black.opacity(0.2)
                VStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(InspectorPlayer.makingTitle).font(.paneFont(11, .medium)).foregroundStyle(.white)
                }
            } else if canMake {
                Color.black.opacity(0.2)
                Button(action: make) { PlayGlyph(symbol: "play.fill") }
                    .buttonStyle(.plain)
                    .accessibilityLabel(InspectorPlayer.makeTitle(speed))
                    .help("Make a \(WorkspaceText.speedName(speed)) copy to play here")
            }
        }
        .playerFrame()
    }
}

/// The 40 pt white circle with a play or pause glyph.
private struct PlayGlyph: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.paneFont(16, .regular))
            .foregroundStyle(Color(white: 0.1))
            .offset(x: symbol == "play.fill" ? 1.5 : 0)
            .frame(width: 40, height: 40)
            .background(Circle().fill(Color.white.opacity(0.95)))
            .shadow(color: .black.opacity(0.25), radius: 4, y: 1)
    }
}

private extension View {
    /// 16:10, as wide as it is offered, whatever the picture inside would like to be; rounded
    /// with a hairline.
    func playerFrame() -> some View {
        Color.clear.aspectRatio(16.0 / 10.0, contentMode: .fit)
            .overlay { self }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.edge, lineWidth: 1))
    }
}

// MARK: With a copy

/// When a player that is not playing is let go of: after this long without playing, with the
/// pointer elsewhere. The still picture comes back; Play starts the copy from the beginning.
enum PlayerIdle {
    static let releaseAfter: Duration = .seconds(30)

    static func shouldRelease(hasPlayer: Bool, isPlaying: Bool, pointerOver: Bool) -> Bool {
        hasPlayer && !isPlaying && !pointerOver
    }
}

/// The picture, its play button, a scrubber and two clocks. It makes no `AVPlayer`, item,
/// layer or observer until Play is pressed or the scrubber is dragged; the clocks show the
/// copy's length from `copySeconds`, so no file is opened to print a duration.
private struct PlayingCopy: View {
    let url: URL
    let picture: CGImage?
    let copySeconds: Double?
    @State private var model: InspectorPlayerModel?
    @State private var hovering = false
    @Environment(PlaybackFocus.self) private var focus: PlaybackFocus?

    private struct IdleKey: Equatable {
        var hasPlayer: Bool
        var isPlaying: Bool
        var pointerOver: Bool
    }

    private var idleKey: IdleKey {
        IdleKey(hasPlayer: model != nil, isPlaying: model?.isPlaying ?? false, pointerOver: hovering)
    }

    /// The player, made when it is first asked for.
    private func ensureModel() -> InspectorPlayerModel {
        if let model { return model }
        let made = InspectorPlayerModel(url: url, knownLength: copySeconds ?? 0)
        model = made
        return made
    }

    /// Plays or pauses, and takes the window's one movie when it plays.
    private func toggle() {
        let model = ensureModel()
        model.toggle()
        if model.isPlaying { focus?.claim(.inspector) }
    }

    /// Lets go of the player and the focus; the still picture shows again.
    private func release() {
        model?.tearDown()
        model = nil
        focus?.release(.inspector)
    }

    private var playing: Bool { model?.isPlaying ?? false }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                ClipPicture(image: picture)
                if let model {
                    PlayerLayerView(player: model.player)
                }
                if model?.failed == true {
                    Color.black.opacity(0.5)
                    Text(InspectorPlayer.failedTitle).font(.paneFont(11, .medium)).foregroundStyle(.white)
                } else {
                    Color.clear.contentShape(Rectangle()).onTapGesture { toggle() }
                    if !playing || hovering {
                        Button { toggle() } label: { PlayGlyph(symbol: playing ? "pause.fill" : "play.fill") }
                            .buttonStyle(.plain)
                            .accessibilityLabel(playing ? InspectorPlayer.pauseTitle : InspectorPlayer.playTitle)
                    }
                }
            }
            .playerFrame()
            .onHover { hovering = $0 }

            Scrubber(model: model, length: copySeconds ?? 0, ensure: ensureModel).padding(.top, 8)
            HStack {
                Text(WorkspaceText.clock(model?.position ?? 0))
                Spacer()
                Text(WorkspaceText.clock(model.map { $0.length > 0 ? $0.length : copySeconds ?? 0 } ?? copySeconds ?? 0))
            }
            .font(.paneMonoFont(10))
            .monospacedDigit()
            .foregroundStyle(Palette.caption)
            .padding(.top, 4)
            .accessibilityHidden(true)
        }
        .onDisappear { release() }
        // A card started a movie: this one lets go, so a file has one player at a time.
        .onChange(of: focus?.holds(.inspector) ?? false) { was, now in
            if was && !now { release() }
        }
        // Paused, or ended, with the pointer elsewhere for a while: let go of the player.
        .task(id: idleKey) {
            let key = idleKey
            guard PlayerIdle.shouldRelease(hasPlayer: key.hasPlayer, isPlaying: key.isPlaying, pointerOver: key.pointerOver) else { return }
            try? await Task.sleep(for: PlayerIdle.releaseAfter)
            if !Task.isCancelled { release() }
        }
        // The window is ordered out, not released, and SwiftUI does not always send
        // `onDisappear` then: pause while it is hidden or fully covered (the idle timer lets
        // go of the player), and let go of it when the window closes.
        .background(WindowVisibility { shown in if !shown { model?.pause() } })
        .background(WindowClosing { release() })
    }
}

private struct Scrubber: View {
    /// Nil until the player is made; a drag makes it through `ensure`.
    let model: InspectorPlayerModel?
    /// The copy's length before the player knows it.
    let length: Double
    let ensure: () -> InspectorPlayerModel
    @State private var dragging = false

    private var shownLength: Double { model.map { $0.length > 0 ? $0.length : length } ?? length }
    private var shownPosition: Double { model?.position ?? 0 }

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let fraction = shownLength > 0 ? min(1, max(0, shownPosition / shownLength)) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.well).frame(height: 6)
                Capsule().fill(Color.accentColor).frame(width: width * fraction, height: 6)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let model = ensure()
                        if !dragging {
                            dragging = true
                            model.beginScrub()
                        }
                        model.scrub(toFraction: value.location.x / width, exact: false)
                    }
                    .onEnded { value in
                        let model = ensure()
                        model.scrub(toFraction: value.location.x / width, exact: true)
                        model.endScrub()
                        dragging = false
                    })
        }
        .frame(height: 24)
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("\(WorkspaceText.clock(shownPosition)) of \(WorkspaceText.clock(shownLength))")
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 5.0 : -5.0
            let model = ensure()
            model.scrub(toSeconds: model.position + step, exact: true)
        }
    }
}
