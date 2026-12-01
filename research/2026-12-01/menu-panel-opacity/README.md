# Why the menu-bar panel looked washed out (2026-12-01)

On macOS 27.2 the menu-bar panel showed whatever was behind it: a screenshot of the panel
over a light grey page read as the intended panel at about half strength, background and
white text alike. The window OneHertz opens at launch looked right. Only numbers are
recorded here.

## How it was measured

A throwaway harness in this package drew `MenuPanel` (the made-up list from
`OneHertzSnapshots`) in a `MenuBarExtra` with `.menuBarExtraStyle(.window)`, opened the
panel, and put a borderless window of solid magenta behind it, then one of solid green.
ScreenCaptureKit captured the panel over each, filtered to the harness's own windows, at
2x. An opaque panel gives the same pixels over both. The figure below is the mean
absolute RGB difference (0 to 255) between the two captures inside the panel, 24 pt in
from each edge. The control window (`NSWindow` with `NSHostingController`) was measured
the same way.

## What the panel is

`MenuBarExtraWindow<AnyView>`, an `NSPanel` at level 101: `isOpaque` false, clear
`backgroundColor`, no `NSVisualEffectView`. The glass is a set of layers (a
`CABackdropLayer` beside the theme frame's material layer, another inside the hosting
view). The rounded corners come from the window's own mask, about 16 pt.

## Results

| Content | Light | Dark |
|---|---|---|
| As shipped in 0.5.0 (no background) | 149.9; 96.6% of pixels differ | 208.7; 97.3% differ |
| `.containerBackground(…, for: .window)` | 149.9 (ignored) | 208.7 (ignored) |
| `panel.isOpaque = true`, `backgroundColor` set from outside | 27; the glass still draws over it | 25 |
| Hiding views named Glass, Backdrop or VisualEffect | 149.9 (nothing to hide) | 208.7 |
| `.background(Color(nsColor: .windowBackgroundColor))` | **0.00**, max 0 | **0.00**, max 0 |
| `.background(.windowBackground)` | 0.00 | 0.00 |
| Control window, every variant | 0.00 | 0.00 |

- As shipped, a text-free strip read (255,130,255) over magenta and (93,255,69) over green
  in light mode, and (255,1,255) against (0.5,160,0.4) in dark: about half the backdrop in
  light mode and nearly all of it in dark.
- The secondary text let the backdrop through too: the RECENT header read (184,39,175)
  over magenta and (4,172,1) over green in light mode. With the background it read
  (172,172,172) over both.
- With the background the corners stay rounded: the 24 pt corner squares differ on 10.9%
  of their pixels, the area outside a 16 pt curve, the same with or without an extra
  `clipShape`.
- The fix as committed (`MenuPanel` paints `windowBackgroundColor` under itself) measured
  0.00, max 0, inside the panel in light and in dark.

The harness opened the panel through a private `NSStatusItem` call, as a test aid; the
app does not use it. About two in five harness runs lost the panel before measuring
(another app's panel or a click elsewhere closes it); those runs were retried.
