import SwiftUI

/// How the window's parts move.
enum Motion {
    /// A column coming or going. It leaves at full speed and slows all the way, with no
    /// ease-in, so the frame after the press already shows it moving, and it has settled in
    /// about 0.4 s; a press on the way turns it round from where it is. The curve is the one
    /// measured in `research/2026-12-10/panel-motion`.
    static let column = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.42)

    /// Nothing moves with Reduce Motion on, or while the person drags the window's edge
    /// across a breakpoint: there the column goes at once, as the drag does.
    static func column(reduceMotion: Bool, resizing: Bool) -> Animation? {
        reduceMotion || resizing ? nil : column
    }
}
