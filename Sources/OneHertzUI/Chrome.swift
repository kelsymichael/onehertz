import AppKit
import SwiftUI

// The window has two layers. Content (the clips, a day's surface, the inspector) is solid.
// Chrome is the rest, and it comes in two kinds:
// - the frame (`ChromeFrame`): one material behind the whole window, which shows as the
//   header and the sidebar because the content panes cover the rest of it;
// - what floats (`chrome(in:)`): glass, and only on a surface content passes under, which
//   is the selection bars.
// Glass with nothing passing under it is only a grey fill, so nothing else is glass.

/// Whether chrome draws its flat stand-in. Neither system glass nor a window material
/// draws offscreen (under `cacheDisplay` a glass surface is bare text), so the snapshot
/// tool sets this and the pictures show a fill and an edge where the running app shows
/// the material.
private struct FlatChromeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    package var flatChrome: Bool {
        get { self[FlatChromeKey.self] }
        set { self[FlatChromeKey.self] = newValue }
    }
}

/// The window's frame: what the header and the sidebar lie on. It is one view behind the
/// whole window and never moves, so a column that slides in or out only covers or
/// uncovers it. In the running app it is the system's sidebar material, translucent to
/// what is behind the window; macOS draws it opaque in a window that is not in front and
/// with Reduce Transparency on. `Palette.chrome` where a material cannot draw.
struct ChromeFrame: View {
    @Environment(\.flatChrome) private var isFlat

    var body: some View {
        if isFlat {
            Palette.chrome
        } else {
            FrameMaterial()
        }
    }
}

private struct FrameMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// The surface of chrome that floats over content: the selection bars. Glass in the
/// running app; `Palette.chrome` and one hairline where glass cannot draw. Under it is a
/// soft shadow, drawn outside the shape only, so the bar reads as lifted off the clips
/// and the glass is not darkened from behind.
private struct ChromeSurface<S: InsettableShape>: ViewModifier {
    @Environment(\.flatChrome) private var isFlat
    let shape: S
    let isInteractive: Bool
    let edge: Bool

    let isLifted: Bool

    func body(content: Content) -> some View {
        if isFlat {
            content
                .background(shape.fill(Palette.chrome))
                .overlay { if edge { shape.strokeBorder(Palette.controlEdge) } }
                .background { if isLifted { LiftShadow(shape: shape) } }
        } else {
            content
                .glassEffect(isInteractive ? .regular.interactive() : .regular, in: shape)
                .background { if isLifted { LiftShadow(shape: shape) } }
        }
    }
}

/// The shadow under a surface that floats: cast by the shape and kept only outside it.
/// To the sides it is kept as far as the bar stands in from its column and no further, so
/// it ends at the column's edge and never lies on the sidebar or the inspector beside it.
private struct LiftShadow<S: InsettableShape>: View {
    let shape: S
    @Environment(\.colorScheme) private var scheme

    /// How far above and below the shape the shadow is kept.
    private static var reach: CGFloat { 40 }

    var body: some View {
        shape
            .fill(Color.black)
            .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.2), radius: 14, y: 5)
            .mask {
                ZStack {
                    Rectangle()
                        .padding(.horizontal, -ChromeMetrics.panelInset)
                        .padding(.vertical, -Self.reach)
                    shape.blendMode(.destinationOut)
                }
                .compositingGroup()
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    /// Floating chrome's surface in a shape. `interactive` is for a surface that is itself
    /// pressed; `edge` is the stand-in's hairline; `lifted` draws the shadow under it.
    func chrome(in shape: some InsettableShape, interactive: Bool = false, edge: Bool = true, lifted: Bool = false) -> some View {
        modifier(ChromeSurface(shape: shape, isInteractive: interactive, edge: edge, isLifted: lifted))
    }
}

enum ChromeMetrics {
    /// A floating bar's corner (a selection bar) and how far it stands in from the column's
    /// sides and foot.
    static let panelRadius: CGFloat = 14
    static let panelInset: CGFloat = 8
}
