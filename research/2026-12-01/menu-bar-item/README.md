# How a MenuBarExtra label reaches the menu bar (2026-12-01)

The menu-bar item was to show a dot and "Rec" when ready, and a red dot and the elapsed
time while recording, at a width that does not change every second. A throwaway harness on
macOS 27.2 put each candidate label in a `MenuBarExtra` (window style), found its
`NSStatusBarButton` in the same process, and read back the image, the title, the item's
width and the accessibility values. Pixels were read from an in-process render of the
status bar view (ScreenCaptureKit cannot see status items; the system draws them). Only
numbers are recorded here.

## SwiftUI flattens the label

The label is never drawn as a view. SwiftUI turns it into the button's `image` and
`title`:

| Label | What the menu bar got |
|---|---|
| The 0.5.0 label (a stroked `Shape` and an SF Symbol) | the symbol only, as a template; the shape was dropped |
| `Circle().fill(.red)` + `Text` | the text only; no image |
| SF Symbol `.foregroundStyle(.red)` + `Text`, also `.renderingMode(.original)` or `.multicolor` | a template symbol: no red |
| SF Symbol with `.symbolRenderingMode(.palette)` + `Text` | red kept |
| Non-template `NSImage` dot + `Text` | red kept, text in `controlTextColor` |
| `Label` with an image icon | the text was dropped |
| Two images | the second was dropped |
| `Text("●").foregroundColor(.red)` + `Text` | one colour: no red |
| One non-template `NSImage` with dot and text drawn in its handler | red kept, text follows light and dark |

`monospacedDigit()`, `.font(.system(size:).monospacedDigit())`, `design: .monospaced` and
an `AttributedString` with a monospaced-digit font were all lost on the way to the title.
With a `Text` title the item was 59 pt at "0:04", 54 at "0:11" and 59 at "0:59": 5 pt
narrower whenever a "1" showed, so it would twitch every few seconds while recording.

`.accessibilityLabel` and `.help` on the label were ignored: the button's
`accessibilityLabel`, help and tool tip stayed nil, and its accessibility title was the
text alone ("0:04") or nothing for an image.

## The badge as built

`MenuBarBadge.image`: one non-template `NSImage`, a 10% `labelColor` pill 18 pt tall with
a 7 pt dot and SF Mono Medium 12 pt text, the text slot at least as wide as "0:00".

| Text | Item width (pt) |
|---|---|
| Rec, 0:00, 0:04, 0:11, 9:59 | 72 |
| 12:34 | 80 |
| 1:02:03 | 94 |

- The width steps only at 10:00 and 1:00:00.
- Updating the image once a second from an `@Observable` model reached the button within
  0.3 s of each tick, at a constant width.
- The drawing handler runs again for each appearance. On a light menu bar the red read
  (244,48,37) and the text about (75,75,75); forced dark, (255,78,67) and (228,228,228).
- The image's `accessibilityDescription` becomes the button's accessibility title
  ("OneHertz, recording, 0:04"), which is what VoiceOver reads.
