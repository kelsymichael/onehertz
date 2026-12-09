# The menu-bar font, and why the guard did not help (2026-12-09)

A dev build of 0.7.2 (build 36, release configuration) quit 31 seconds into a recording on
macOS 27.2.1 (26B131): the third time, after 2026-12-01 and 2026-12-04
(`research/2026-12-04/quit-while-recording`). Same exception, same Core Text frames:

    NSInvalidArgumentException
    *** -[__NSPlaceholderDictionary initWithObjects:forKeys:count:]:
        attempt to insert nil object from objects[0]
    ... TAttributes::ApplyFont ... CTLineCreateWithAttributedString ...
    -[NSAttributedString(NSStringDrawing) size]
    MenuBarBadge.image(typesetter:)          MenuBarMark.swift:96
    Guarded.run / OHZCatching                Guard.m:5

This time the raise was under `Guarded.run`, and the process still aborted:
`objc_exception_throw -> __cxa_throw -> failed_throw -> std::terminate`. The search for a
handler ended without finding the `@catch` three frames up.

## What was measured (06:15 to 06:50 MST, the raise reproducing throughout)

Each probe draws a 60 x 22 pt image with a drawing handler into a bitmap, in a loop, and
writes no files.

- `RaiseProbe.m` (plain Objective-C, the font made inside the handler, `@try` around the
  layout): 1 to 532 raises per 200,000 draws, all caught. Every one came from the probe's
  own attribute dictionary literal: `objects[0]`, the font, was nil.
- `FontFactories.m`: which call returns nil when nothing holds the font between draws.
  `monospacedSystemFontOfSize:weight:` did, 43 to 2,810 times in 200,000;
  `systemFontOfSize:weight:`, `monospacedDigitSystemFontOfSize:weight:` and
  `systemFontOfSize:` never did (200,000 each, twice).
- `WhichIsNil.m`: with one monospaced font held for the whole run, no call returned nil and
  no layout raised (600,000 draws). `labelColor` was never nil.
- `GuardProbe.swift` (the app's `Guarded.run` from `OneHertzCore`, built against this
  package): the app's pattern, a new font inside the handler at every draw, aborted on 3
  runs of 3 in release and 2 of 2 in debug with the stack above, the raise under
  `Guarded.run`. Swift counted no nil font before it died: the call is declared nonnull,
  so Swift cannot see the nil, and it travels inside the attribute dictionary to Core
  Text, which raises when it copies the dictionary. With the font from `HeldFont` (run it
  with a second argument): 900,000 draws, no raise, while the old pattern was still
  aborting in the same minute.
- A plain `NSException.raise()` under `Guarded.run` is caught in release as in debug
  (`anObjectiveCExceptionBecomesASwiftError`, `swift test -c release`).

## What follows

- The cause of all three quits is a nil font, not the text and not the status item:
  `MenuBarBadge.font` was a computed property, so every draw of a recording asked AppKit
  for the monospaced system font again and nothing held the last one.
- An exception raised from inside Core Text on that nil is not catchable from the app.
  Why was not established (the guess: Core Text's C++ frames cannot be unwound through).
  `Guarded` stays for what it does catch (making an `AVAssetWriterInput`), but it is not
  what protects text.
- The fix: `HeldFont` makes the font once, through `OHZMonospacedSystemFont`, a call
  declared nullable, and keeps it for the life of the process; with no font the item
  shows its dot alone. `noSwiftSourceAsksAppKitForTheMonospacedSystemFont` keeps the old
  call out.

Not established: why AppKit returns nil (it comes and goes with something in the system's
state, as on 2026-12-04), and whether a held font can still fail inside Core Text for
another reason. The stop alarm and `Recovery` remain the net for that.

To build `GuardProbe.swift`: a scratch SwiftPM package outside the repository with this
package as a path dependency (`<local path>`) and `OneHertzCore` as the product.
