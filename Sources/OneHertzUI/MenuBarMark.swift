import AppKit
import OneHertzCore
import SwiftUI

/// What the menu-bar item says: a dot and a few characters on a soft pill. "● Rec" when
/// ready; a red dot and the time while recording ("● 0:04").
///
/// Plain values, so a tool can draw it in any state.
package struct MenuBarBadge: Equatable, Sendable {
    package enum Dot: Equatable, Sendable {
        /// Ready to record: grey.
        case ready
        /// Recording or saving: red.
        case recording
        /// Paused: orange, with the time recorded so far standing still.
        case paused
        /// Starting, before the first frame: a faint red.
        case starting
        /// Something needs a look (a recording cut short, a failed update): orange.
        case attention
        /// An update is waiting: the accent colour.
        case update
    }

    package var dot: Dot
    package var text: String
    /// What VoiceOver reads for the item.
    package var spoken: String

    package init(dot: Dot, text: String, spoken: String) {
        self.dot = dot
        self.text = text
        self.spoken = spoken
    }

    package static let readyText = "Rec"

    // Measured on macOS 27 (research/2026-12-01/menu-bar-item): the status item keeps only
    // one Text and one Image of a SwiftUI label. A Circle or a Shape is dropped, a symbol
    // becomes a template (no red), and Text loses `monospacedDigit()`, so a "1" made the
    // item 5 pt narrower every few seconds. One non-template image keeps the red dot, a
    // fixed width, and colours that its drawing handler picks for the menu bar's light or
    // dark appearance each time the item is drawn.
    /// One font for the life of the app, and nil when AppKit has none to give: asking for a
    /// new one at every draw is what made the app quit mid-recording (`HeldFont`).
    static let heldFont = HeldFont(monospacedOfSize: 12, weight: .medium)
    static var font: NSFont? { heldFont.value }
    static let height: CGFloat = 18
    static let dotSize: CGFloat = 7
    static let gap: CGFloat = 5
    static let padding: CGFloat = 7
    /// Room for "0:00", so the item keeps its width from "Rec" to a recording's first nine
    /// minutes; it grows only at 10:00 and 1:00:00.
    static let minimumText = "0:00"

    /// Measures and draws the item's text. The system's own, except in a test.
    struct Typesetter: Sendable {
        var size: @Sendable (NSAttributedString) -> NSSize
        var draw: @Sendable (NSAttributedString, NSPoint) -> Void

        static let system = Typesetter(size: { $0.size() }, draw: { $0.draw(at: $1) })
    }

    /// The width kept for a character when the text cannot be measured: 12 pt SF Mono's
    /// advance, rounded up.
    static let fallbackAdvance: CGFloat = 8

    /// The item as a non-template image. Its size depends only on the text.
    package var image: NSImage { image(typesetter: .system) }

    /// Laying out text can raise an Objective-C exception: on macOS 27.2.1 Core Text did,
    /// from `size()`, when the item was redrawn for the menu bar's other copies, and the
    /// app quit mid-recording (research/2026-12-04/quit-while-recording). The item is
    /// redrawn every second of a recording, so its text is measured and drawn under
    /// `Guarded`: when that fails the item keeps a fixed width and shows its dot alone
    /// until the next redraw. `Guarded` did not stop the third quit (2026-12-09): the raise
    /// came from a nil font, which is why the font is `heldFont` and no text is laid out
    /// without one.
    func image(typesetter: Typesetter) -> NSImage {
        let font = Self.font
        func measured(_ string: String) -> CGFloat? {
            guard let font else { return nil }
            return try? Guarded.run("measuring the menu-bar item") {
                typesetter.size(NSAttributedString(string: string, attributes: [.font: font])).width
            }
        }
        let longest = text.count >= Self.minimumText.count ? text : Self.minimumText
        let textWidth = ceil(
            measured(text).flatMap { own in measured(Self.minimumText).map { max(own, $0) } }
                ?? CGFloat(longest.count) * Self.fallbackAdvance)
        let size = NSSize(width: Self.padding * 2 + Self.dotSize + Self.gap + textWidth, height: Self.height)
        let text = self.text
        let dot = self.dot
        let image = NSImage(size: size, flipped: false) { rect in
            // Runs again for each appearance, so `labelColor` here is the menu bar's own.
            NSColor.labelColor.withAlphaComponent(0.1).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
            let ink = Self.color(for: dot)
            ink.setFill()
            let dotRect = NSRect(
                x: Self.padding, y: (rect.height - Self.dotSize) / 2, width: Self.dotSize, height: Self.dotSize)
            NSBezierPath(ovalIn: dotRect).fill()
            guard let font else { return true }
            try? Guarded.run("drawing the menu-bar item") {
                let drawn = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
                let line = typesetter.size(drawn)
                // Centred in its slot, so "Rec" sits in the middle of the room kept for "0:00".
                let x = dotRect.maxX + Self.gap + ((textWidth - line.width) / 2).rounded()
                typesetter.draw(drawn, NSPoint(x: x, y: ((rect.height - line.height) / 2).rounded()))
            }
            return true
        }
        // A template image loses the red dot.
        image.isTemplate = false
        image.accessibilityDescription = spoken
        return image
    }

    static func color(for dot: Dot) -> NSColor {
        switch dot {
        case .ready: .labelColor.withAlphaComponent(0.7)
        case .recording: .systemRed
        case .paused: .systemOrange
        case .starting: .systemRed.withAlphaComponent(0.4)
        case .attention: .systemOrange
        case .update: .controlAccentColor
        }
    }
}

/// The menu-bar item, read from the model.
package struct MenuBarMark: View {
    let model: RecorderModel

    package init(model: RecorderModel) {
        self.model = model
    }

    package var body: some View {
        Image(nsImage: badge.image)
    }

    var badge: MenuBarBadge {
        func badge(_ dot: MenuBarBadge.Dot, showing text: String = MenuBarBadge.readyText, _ status: String) -> MenuBarBadge {
            MenuBarBadge(dot: dot, text: text, spoken: "OneHertz, \(status)")
        }
        let clock = Format.clock(model.elapsed)
        switch model.phase {
        case .recording: return badge(.recording, showing: clock, "recording, \(clock)")
        case .paused: return badge(.paused, showing: clock, "paused at \(clock)")
        case .starting: return badge(.starting, showing: "0:00", "starting")
        case .stopping: return badge(.recording, showing: clock, "saving the recording")
        case .idle: break
        }
        if model.updater.isRestarting { return badge(.ready, "restarting") }
        if model.notice != nil || model.updater.hasError { return badge(.attention, "needs attention") }
        if model.updater.isBuilding { return badge(.update, "building an update") }
        if model.updater.readyApp != nil { return badge(.update, "update ready") }
        if model.releaseUpdater.availableVersion != nil { return badge(.update, "update available") }
        if model.hasWorkInFlight { return badge(.ready, "making a playback copy") }
        return badge(.ready, "ready")
    }
}
