import SwiftUI

/// How the window's parts move.
enum Motion {
    /// A column coming or going. It leaves at full speed and slows all the way, with no
    /// ease-in, so the frame after the press already shows it moving, and it has settled in
    /// about 0.4 s; a press on the way turns it round from where it is. The curve is the one
    /// measured in `research/2026-12-10/panel-motion`.
    static let column = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.42)

    /// A page of the first-run window coming or going: the column's curve, a little longer
    /// for a window's width of travel.
    static let page = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.55)

    /// How long each part of a page waits on the one before it.
    static let pageStagger = 0.045

    /// The curve for the part of a page that is `order` parts down it; none with Reduce Motion.
    /// A part of a page that is leaving waits a quarter as long, so the last of it is not
    /// still in the window when the new page has arrived.
    static func page(reduceMotion: Bool, order: Int = 0, leaving: Bool = false) -> Animation? {
        reduceMotion ? nil : page.delay(Double(order) * pageStagger * (leaving ? 0.25 : 1))
    }

    /// The mark of a segmented control going to the segment pressed: the column's curve over
    /// a control's width, so it is there in about a quarter of a second.
    static let segment = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.3)

    static func segment(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : segment }

    /// Nothing moves with Reduce Motion on, or while the person drags the window's edge
    /// across a breakpoint: there the column goes at once, as the drag does.
    static func column(reduceMotion: Bool, resizing: Bool) -> Animation? {
        reduceMotion || resizing ? nil : column
    }
}
