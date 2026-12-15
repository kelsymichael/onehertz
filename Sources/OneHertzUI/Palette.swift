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
    /// The "Stats & Display" popover's ground: a step off everything it opens over (a
    /// day's surface, the canvas, the list's rows), darker than them in light and lighter
    /// in dark, and the header's own tone (`chrome`'s values), since it hangs from the
    /// header. With the inspector's fill it was one level from a day's surface in light
    /// and darker than one in dark, and in light its white tiles were 6 levels off it.
    static let popover = adaptive(light: NSColor(srgbRed: 0.945, green: 0.947, blue: 0.957, alpha: 1), dark: NSColor(white: 0.19, alpha: 1))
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
    /// The Record button: the window's opposite, near black on a light window and near
    /// white on a dark one, as fixed values. It was the label colour (`Color.primary`). In
    /// a screenshot of the menu-bar panel a shape filled with it was a pale grey (195 of
    /// 255 in the light appearance, against 35 in the window; 2026-12-15), so Record
    /// looked switched off in the one place a person goes to press it. Why is a guess:
    /// that panel is the system's glass and draws a system colour by its own rules (see
    /// `recordRed`). A colour with its own values is drawn as it is. Seen in the panel
    /// (screen captures of the running app, 2026-12-15): a flat 33 of 255 in the light
    /// appearance and 229 in the dark one, the button's words readable on both.
    static let recordFill = adaptive(light: NSColor(white: 0.13, alpha: 1), dark: NSColor(white: 0.9, alpha: 1))
    /// The state colours where they lie on a surface that is not the window's own tone:
    /// the Record button (the window's opposite) and the dark pills (the preview card's,
    /// the one over a clip's picture). They are the system's red, green and orange for a
    /// dark appearance, as fixed values (read from AppKit on macOS 27.2: 255, 66, 69;
    /// 48, 209, 88; 255, 146, 48). The menu-bar panel does not draw a system colour
    /// as it is: it comes out darker in the light appearance and lighter in the dark one,
    /// which is right on the panel's own ground (the header's green dot was clear in
    /// both) and wrong on a surface of the other tone. Seen in screen captures of the
    /// panel, 2026-12-15: Record's dot (`.red`) was a dark red, 157, 0, 0, on the
    /// near-black button in light and a pale pink, 254, 212, 214, on the near-white one
    /// in dark, where the window's was a clear red (243, 80, 73); the preview card's
    /// green dot was a dark green, 1, 109, 12, on its pill in light and clear in dark.
    /// What the panel does to a system colour is a guess from those captures. A colour
    /// with its own values is drawn as it is there (`recordFill`, the pill, the sketch).
    /// Seen in the panel with these, light and dark: Record's dot one clear red in both
    /// (235, 81, 77 as captured) and the card's green dot one clear green in both. Not
    /// seen there: the orange, and the red on a pill, which need a recording.
    static let recordRed = Color(red: 1, green: 66 / 255, blue: 69 / 255)
    static let readyGreen = Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)
    static let waitingOrange = Color(red: 1, green: 146 / 255, blue: 48 / 255)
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
