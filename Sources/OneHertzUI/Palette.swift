import AppKit
import SwiftUI

/// The few fills the window draws itself, each with a light and a dark value. Everything
/// else is a system colour, so it follows the appearance on its own.
enum Palette {
    /// The capture pane on the left: a shade darker than the window in light mode, a shade
    /// lighter in dark mode.
    static let pane = adaptive(light: NSColor(white: 0, alpha: 0.035), dark: NSColor(white: 1, alpha: 0.035))
    /// Hairlines: the line between the panes, under the clips header, above the footer.
    static let line = adaptive(light: NSColor(white: 0, alpha: 0.09), dark: NSColor(white: 1, alpha: 0.09))
    /// A clip card, the display picker, a notice.
    static let card = adaptive(light: .white, dark: NSColor(white: 1, alpha: 0.05))
    /// The card's hairline edge.
    static let edge = adaptive(light: NSColor(white: 0, alpha: 0.1), dark: NSColor(white: 1, alpha: 0.1))
    /// A list row under the pointer.
    static let hover = adaptive(light: NSColor(white: 0, alpha: 0.055), dark: NSColor(white: 1, alpha: 0.075))
    /// The track behind the grid/list switch.
    static let well = adaptive(light: NSColor(white: 0, alpha: 0.065), dark: NSColor(white: 1, alpha: 0.1))
    /// The selected side of the grid/list switch.
    static let wellSelection = adaptive(light: .white, dark: NSColor(white: 1, alpha: 0.2))
    /// A clip's share and folder buttons.
    static let chip = adaptive(light: .white, dark: NSColor(white: 0.24, alpha: 1))
    static let chipEdge = adaptive(light: NSColor(white: 0, alpha: 0.12), dark: NSColor(white: 1, alpha: 0.08))
    /// How long a copy plays: sky blue, darker on a light window.
    static let length = adaptive(
        light: NSColor(srgbRed: 0.008, green: 0.518, blue: 0.78, alpha: 1),
        dark: NSColor(srgbRed: 0.22, green: 0.741, blue: 0.973, alpha: 1))
    /// A warning tag's text: a dark orange on a light window, a light one on a dark window.
    static let warningText = adaptive(
        light: NSColor(srgbRed: 0.72, green: 0.36, blue: 0.0, alpha: 1),
        dark: NSColor(srgbRed: 1.0, green: 0.68, blue: 0.26, alpha: 1))
    /// The same on the dark pills over a picture.
    static let lengthOnPicture = Color(red: 0.49, green: 0.827, blue: 0.988)
    /// Text on the Record button: the window's own background, so the button reads as its
    /// opposite (dark on a light window, light on a dark one).
    static let onPrimary = Color(nsColor: .windowBackgroundColor)
    /// Behind a picture that has not arrived yet, and the preview card when idle.
    static let blank = LinearGradient(
        colors: [Color(red: 0.06, green: 0.09, blue: 0.16), Color(red: 0.12, green: 0.11, blue: 0.29), Color(red: 0.09, green: 0.09, blue: 0.11)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
    /// A pill over a picture.
    static let pill = Color.black.opacity(0.55)

    static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }
}
