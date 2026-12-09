import AVFoundation
import OneHertzCore
import SwiftUI

/// What lies over a clip card's picture: the round button and, once it is pressed, the
/// share copy playing in place of the picture. A card that is not playing holds no
/// `AVPlayer` and no player layer; the one that is lets go of them when another movie
/// starts, when it scrolls away, when the list changes under it and when its window is
/// hidden, covered or closed. The movie is the model's answer `playback`, the same one the
/// inspector plays (never the master). Only the button takes clicks; the rest of the
/// picture is the card's own.
struct CardPlayOverlay: View {
    let clip: Clip
    let isHovered: Bool
    let isSelected: Bool
    /// The share copy the model would play for this clip (`.none` if none is made).
    let playback: ClipPlayback
    /// The share speed a click would make, when there is no copy.
    let speed: ShareExporter.Speed
    let focus: PlaybackFocus?
    let select: () -> Void
    /// Makes the share copy, for a clip that has none.
    let make: () -> Void

    @State private var model: InspectorPlayerModel?

    private var owner: PlaybackFocusState.Owner { .card(clip.recording.id) }
    private var mode: CardPlayMode { CardPlayMode.mode(for: clip, playableKind: playback.url == nil ? nil : playback.kind) }
    private var isPlaying: Bool { model?.isPlaying ?? false }

    private var showsButton: Bool {
        guard mode != .none else { return false }
        if isPlaying { return isHovered }
        return isHovered || isSelected || model != nil
    }

    var body: some View {
        ZStack {
            if let model {
                PlayerLayerView(player: model.player, gravity: .resizeAspectFill).allowsHitTesting(false)
                progress(model)
                if model.failed {
                    Color.black.opacity(0.5).allowsHitTesting(false)
                    Text(InspectorPlayer.failedTitle).font(.paneFont(10, .medium)).foregroundStyle(.white).allowsHitTesting(false)
                }
            }
            if (isHovered || isSelected) && !isPlaying {
                Color.black.opacity(0.15).allowsHitTesting(false)
            }
            if showsButton {
                Button(action: press) { glyph }
                    .buttonStyle(.plain)
                    .accessibilityLabel(buttonTitle)
                    .help(buttonTitle)
            }
        }
        .onChange(of: focus?.holds(owner) ?? false) { was, now in
            if was && !now { stop() }
        }
        .onChange(of: playback.url) { stop() }
        .onChange(of: mode) { if mode == .none { stop() } }
        .onDisappear { stop() }
        // Only a playing card pays for these two.
        .background {
            if model != nil {
                WindowVisibility { shown in if !shown { stop() } }
                WindowClosing { stop() }
            }
        }
    }

    private var buttonTitle: String {
        switch mode {
        case .none: ""
        case .make: InspectorPlayer.makeTitle(speed)
        case .play: isPlaying ? InspectorPlayer.pauseTitle : InspectorPlayer.playTitle
        }
    }

    private var glyph: some View {
        Image(systemName: mode == .make || !isPlaying ? "play.fill" : "pause.fill")
            .font(.paneFont(14, .bold))
            .foregroundStyle(Color(white: 0.09))
            .offset(x: isPlaying ? 0 : 1)
            .frame(width: 32, height: 32)
            .background(Circle().fill(Color.white.opacity(0.95)))
            .shadow(color: .black.opacity(0.1), radius: 3, y: 3)
    }

    private func progress(_ model: InspectorPlayerModel) -> some View {
        GeometryReader { proxy in
            let fraction = model.length > 0 ? min(1, max(0, model.position / model.length)) : 0
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.white.opacity(0.25))
                    Rectangle().fill(Color.accentColor).frame(width: proxy.size.width * fraction)
                }
                .frame(height: 3)
            }
        }
        .allowsHitTesting(false)
    }

    private func press() {
        select()
        focus?.noteButtonPress()
        switch mode {
        case .none:
            return
        case .make:
            make()
        case .play(_):
            guard let url = playback.url else { return }
            if model?.failed == true {
                stop()
                return
            }
            let player = model ?? InspectorPlayerModel(url: url)
            model = player
            player.toggle()
            if player.isPlaying { focus?.claim(owner) }
        }
    }

    /// Lets go of the player and of the focus, if it is this card's.
    private func stop() {
        model?.tearDown()
        model = nil
        focus?.release(owner)
    }
}
