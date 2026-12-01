import AppKit
import SwiftUI

/// The few fills the window draws itself, each with a light and a dark value. Everything
/// else is a system colour, so it follows the appearance on its own.
enum Palette {
    /// The header card behind the status and the Record button.
    static let card = adaptive(light: NSColor(white: 0, alpha: 0.035), dark: NSColor(white: 1, alpha: 0.06))
    /// The card's hairline edge.
    static let edge = adaptive(light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 1, alpha: 0.09))
    /// A row under the pointer.
    static let hover = adaptive(light: NSColor(white: 0, alpha: 0.055), dark: NSColor(white: 1, alpha: 0.075))
    /// The square behind a row's play button when the row is not under the pointer.
    static let well = adaptive(light: NSColor(white: 0, alpha: 0.065), dark: NSColor(white: 1, alpha: 0.11))
    /// A row's share and folder buttons: white on a light window, a lighter grey on a dark one.
    static let chip = adaptive(light: .white, dark: NSColor(white: 1, alpha: 0.12))
    static let chipEdge = adaptive(light: NSColor(white: 0, alpha: 0.12), dark: NSColor(white: 1, alpha: 0.06))
    /// Text on the Record button: the window's own background, so the button reads as its
    /// opposite (dark on a light window, light on a dark one).
    static let onPrimary = Color(nsColor: .windowBackgroundColor)

    static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }
}
