import AppKit
import OneHertzCore
import SwiftUI

/// The few fills the window draws itself, each with a light and a dark value. Everything
/// else is a system colour, so it follows the appearance on its own.
enum Palette {
    /// The capture pane on the left: a shade darker than the window in light mode, a shade
    /// lighter in dark mode.
    static let pane = adaptive(light: NSColor(white: 0, alpha: 0.035), dark: NSColor(white: 1, alpha: 0.035))
    /// The workspace's own fills, light values as the design draws them. They are new names:
    /// `pane` above also paints the menu-bar panel and stays as it is.
    /// The centre column behind the clips.
    static let canvas = adaptive(light: NSColor(white: 1, alpha: 1), dark: NSColor(white: 0.12, alpha: 1))
    /// Chrome where glass cannot draw (the snapshot tool's pictures): the header, the
    /// sidebar, the selection bars. See `chrome(in:)`.
    static let chrome = adaptive(light: NSColor(srgbRed: 0.945, green: 0.947, blue: 0.957, alpha: 1), dark: NSColor(white: 0.19, alpha: 1))
    /// A day's surface in the clips.
    static let strip = adaptive(light: NSColor(srgbRed: 0.969, green: 0.973, blue: 0.98, alpha: 1), dark: NSColor(white: 0.155, alpha: 1))
    /// A row lifted off its list during a drag.
    static let lifted = adaptive(light: NSColor(srgbRed: 0.918, green: 0.922, blue: 0.937, alpha: 1), dark: NSColor(white: 0.225, alpha: 1))
    /// The inspector on the right.
    static let inspector = adaptive(light: NSColor(srgbRed: 0.973, green: 0.973, blue: 0.98, alpha: 1), dark: NSColor(white: 0.14, alpha: 1))
    /// A selected clip's ring and the fill behind a selected row.
    static let selection = Color.accentColor
    static let selectionFill = Color.accentColor.opacity(0.14)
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
    /// The track's fill when pressed, and a quiet toggle that is on.
    static let wellOn = adaptive(light: NSColor(white: 0, alpha: 0.12), dark: NSColor(white: 1, alpha: 0.18))
    /// An ordinary button or menu: white on a light window, a lift on a dark one.
    static let control = adaptive(light: .white, dark: NSColor(white: 1, alpha: 0.1))
    /// The same over a picture, where a see-through fill would not read: solid.
    static let controlOnPicture = adaptive(light: .white, dark: NSColor(white: 0.24, alpha: 1))
    /// The one hairline around a control.
    static let controlEdge = adaptive(light: NSColor(white: 0, alpha: 0.12), dark: NSColor(white: 1, alpha: 0.12))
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

    /// A project's dot: the system colours, so they follow the appearance.
    static func project(_ colour: ProjectList.Colour) -> Color {
        switch colour {
        case .blue: Color(nsColor: .systemBlue)
        case .purple: Color(nsColor: .systemPurple)
        case .pink: Color(nsColor: .systemPink)
        case .red: Color(nsColor: .systemRed)
        case .orange: Color(nsColor: .systemOrange)
        case .green: Color(nsColor: .systemGreen)
        case .grey: Color(nsColor: .systemGray)
        }
    }

    static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }
}
