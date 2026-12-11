import SwiftUI

/// Whether chrome draws its flat stand-in. System glass does not draw offscreen (under
/// `cacheDisplay` a glass surface is bare text), so the snapshot tool sets this and the
/// pictures show a fill and an edge where the running app shows glass.
private struct FlatChromeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    package var flatChrome: Bool {
        get { self[FlatChromeKey.self] }
        set { self[FlatChromeKey.self] = newValue }
    }
}

/// The one surface of the window's chrome: the header, the sidebar, the selection bars
/// and a heading's capsules. Glass in the running app; `Palette.chrome` and one hairline
/// where glass cannot draw. Day surfaces and clip cards are not chrome.
private struct ChromeSurface<S: InsettableShape>: ViewModifier {
    @Environment(\.flatChrome) private var isFlat
    let shape: S
    let isInteractive: Bool
    let edge: Bool

    func body(content: Content) -> some View {
        if isFlat {
            content
                .background(shape.fill(Palette.chrome))
                .overlay { if edge { shape.strokeBorder(Palette.controlEdge) } }
        } else {
            content.glassEffect(isInteractive ? .regular.interactive() : .regular, in: shape)
        }
    }
}

extension View {
    /// Chrome's surface in a shape. `interactive` is for a surface that is itself pressed
    /// (a capsule button); `edge` is the stand-in's hairline, off for a surface that runs
    /// to the window's edges.
    func chrome(in shape: some InsettableShape, interactive: Bool = false, edge: Bool = true) -> some View {
        modifier(ChromeSurface(shape: shape, isInteractive: interactive, edge: edge))
    }
}

enum ChromeMetrics {
    /// A floating panel's corner (the sidebar, a selection bar) and how far it stands in
    /// from the window's edge or the column's.
    static let panelRadius: CGFloat = 14
    static let panelInset: CGFloat = 8
}
