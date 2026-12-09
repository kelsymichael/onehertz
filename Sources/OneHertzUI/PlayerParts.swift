import AVFoundation
import AppKit
import CoreGraphics
import Observation
import SwiftUI

// What the inspector's player and a clip card's player share: the window-closing hook, the
// layer host and the player model. (Moved out of InspectorPlayer.swift, unchanged except
// that the hook and the host are no longer private and the host takes a video gravity.)

/// Calls `closed` when the window it is in closes.
struct WindowClosing: NSViewRepresentable {
    let closed: @MainActor () -> Void

    func makeNSView(context: Context) -> Reporter { Reporter(closed: closed) }

    func updateNSView(_ view: Reporter, context: Context) { view.closed = closed }

    final class Reporter: NSView {
        var closed: @MainActor () -> Void
        private var observer: NSObjectProtocol?

        init(closed: @escaping @MainActor () -> Void) {
            self.closed = closed
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard let window else { return }
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.closed() }
            }
        }

        isolated deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }
}

/// Hosts an `AVPlayerLayer`.
struct PlayerLayerView: NSViewRepresentable {
    let player: AVPlayer
    var gravity: AVLayerVideoGravity = .resizeAspect

    final class LayerView: NSView {
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
        }
        @available(*, unavailable) required init?(coder: NSCoder) { nil }
        override func makeBackingLayer() -> CALayer { AVPlayerLayer() }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeNSView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer.videoGravity = gravity
        view.playerLayer.player = player
        return view
    }

    func updateNSView(_ view: LayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }

    static func dismantleNSView(_ view: LayerView, coordinator: ()) {
        view.playerLayer.player = nil
    }
}

// MARK: The player

/// One `AVPlayer` on one share copy, with the position and length on the copy's own clock.
/// `tearDown()` (also run when this goes away) pauses it and lets go of the item, the time
/// observer and the end-of-play observer, so nothing keeps the player alive.
@MainActor
@Observable
final class InspectorPlayerModel {
    @ObservationIgnored let player: AVPlayer
    private(set) var position: Double = 0
    private(set) var length: Double = 0
    private(set) var isPlaying = false
    private(set) var failed = false
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var durationTask: Task<Void, Never>?
    @ObservationIgnored private var scrubbing = false
    @ObservationIgnored private var resumesAfterScrub = false
    @ObservationIgnored private var isTornDown = false

    /// Players alive now (made and not torn down): the one-player rules are checked by it.
    private(set) static var liveCount = 0

    /// `knownLength` is the copy's length from what the model already knows, so the clock and
    /// a scrub work at once; the asset's own duration replaces it when it loads.
    init(url: URL, knownLength: Double = 0) {
        Self.liveCount += 1
        length = knownLength.isFinite ? max(0, knownLength) : 0
        let item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        player.actionAtItemEnd = .pause
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.finished() }
        }
        let asset = item.asset
        durationTask = Task { [weak self] in
            do {
                let duration = try await asset.load(.duration).seconds
                if duration.isFinite, !Task.isCancelled { self?.length = duration }
            } catch {
                if !Task.isCancelled { self?.failed = true }
            }
        }
    }

    isolated deinit { tearDown() }

    func tearDown() {
        guard !isTornDown else { return }
        isTornDown = true
        Self.liveCount -= 1
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        durationTask?.cancel()
        durationTask = nil
        player.replaceCurrentItem(with: nil)
        isPlaying = false
    }

    /// Stops playing without letting go of the item (the window is hidden or covered).
    func pause() {
        guard !isTornDown else { return }
        player.pause()
        isPlaying = false
        resumesAfterScrub = false
    }

    func toggle() {
        guard !isTornDown, !failed else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            if length > 0, position >= length - 0.05 {
                player.seek(to: .zero)
                position = 0
            }
            player.play()
            isPlaying = true
        }
    }

    func beginScrub() {
        scrubbing = true
        resumesAfterScrub = isPlaying
        if isPlaying {
            player.pause()
            isPlaying = false
        }
    }

    func endScrub() {
        scrubbing = false
        if resumesAfterScrub, position < length - 0.05 {
            player.play()
            isPlaying = true
        }
        resumesAfterScrub = false
    }

    func scrub(toFraction fraction: Double, exact: Bool) {
        scrub(toSeconds: min(1, max(0, fraction)) * length, exact: exact)
    }

    func scrub(toSeconds seconds: Double, exact: Bool) {
        guard !isTornDown, length > 0, seconds.isFinite else { return }
        let clamped = min(length, max(0, seconds))
        position = clamped
        let target = CMTime(seconds: clamped, preferredTimescale: 600)
        guard target.isValid else { return }
        if exact {
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        } else {
            player.seek(to: target)
        }
    }

    private func tick(_ time: CMTime) {
        guard !scrubbing, time.isValid, time.seconds.isFinite else { return }
        position = max(0, time.seconds)
    }

    private func finished() {
        isPlaying = false
        if length > 0 { position = length }
    }
}
