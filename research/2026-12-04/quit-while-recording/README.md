# The app quit while recording (2026-12-04)

OneHertz 0.6.0 (build 202612012005) quit twice in the middle of a recording, on macOS
27.2.1 (26B131): on 2026-12-01, 47 seconds into a recording, and on 2026-12-04, 22 minutes
in. Each left a master with no `summary.json`. Both crash reports say the same thing.

## What the crash reports say

`EXC_CRASH (SIGABRT)`, `abort() called`, on the main thread, from an Objective-C exception
nobody caught:

    NSInvalidArgumentException
    *** -[__NSPlaceholderDictionary initWithObjects:forKeys:count:]:
        attempt to insert nil object from objects[0]

The stack, innermost first (identical in both reports):

    -[__NSPlaceholderDictionary initWithObjects:forKeys:count:]
    -[NSDictionary initWithDictionary:copyItems:]
    TAttributes::ApplyFont(...)                      CoreText
    TTypesetterAttrString::Initialize(...)           CoreText
    CTLineCreateWithAttributedString                 CoreText
    __NSCoreTypesetterCreateBaseLineFromAttributedString
    -[NSAttributedString(NSStringDrawing) size]      UIFoundation
    OneHertz (two frames: the drawing handler of MenuBarBadge.image)
    -[NSCustomImageRep draw]
    ...
    -[NSStatusBarButtonCell drawWithFrame:inView:]
    -[NSView(CacheDisplay) _cacheDisplayInRect:toBitmapImageRep:includeSubviews:]
    -[NSStatusItem _redrawReplicantSnapshot:sourceView:]
    -[NSStatusItem _updateReplicants]
    __NSFireDelayedPerform                           (a run-loop timer)

So: AppKit was redrawing the menu-bar item for its other copies (one per display or
space), the item's image ran its drawing handler, the handler measured its text with
`NSAttributedString.size()`, and Core Text raised. No other thread was doing anything of
ours: the encoder and movie-writer threads were waiting.

Why only while recording: at rest the item reads "● Rec" and is drawn once. While
recording its text changes every second, so the image is rebuilt and redrawn every second.
Swift cannot catch an Objective-C exception, and a timer callback has no handler of its
own, so the exception ended the process with the movie open.

## Where in Core Text

Disassembling `TAttributes::ApplyFont` on 27.2.1: the frame's return address (+264) follows
a `CFDictionaryCreateMutableCopy` of the attribute dictionary it was handed. It takes that
branch when its pass over the attributes did not come back with a font applied. The copy
then finds a nil value for the dictionary's first key. What we pass holds an `NSFont` from
`monospacedSystemFont(ofSize: 12, weight: .medium)` (and `labelColor` when drawing), never
nil; whether Core Text is handed that dictionary or one UIFoundation derived from it was
not determined.

## Reproducing it

`StatusItemRedraw.swift` is the 0.6.0 drawing code in a bare AppKit program: a status item
whose image is replaced and drawn into a bitmap in a loop. It writes no files.

- At 12:20 on 2026-12-04 it failed on 6 runs of 6, within about a second each, with the
  same exception and the same Core Text frames. Those failures were in the measuring
  before the image is made (`NSString.size(withAttributes:)`), not in the drawing handler:
  the fault is in laying out text with that font, wherever it is asked for.
- From 12:27 on the same binary passed every time: several runs of 200,000 redraws, then
  64 runs of 60,000 between 12:33 and 12:49.
- `TextMeasureProbe.swift` (no status item, no app: only measuring, 2,000,000 times each
  with a fresh font, a shared font, the proportional system font and the monospaced-digit
  one) never failed.

So the fault depends on something in the system's state that comes and goes, not on the
text or on how often it is drawn. What that state is was not found. This matches the two
crashes: neither the 47th second nor the 1,321st is special.

## What the app does now

- `Guarded.run` (one Objective-C function in the `OneHertzGuard` target) catches an
  Objective-C exception and throws it as a Swift error.
- `MenuBarBadge.image` measures and draws its text under it. When layout fails the item
  keeps a fixed width and shows its dot alone until the next redraw, a second later.
- The other calls known to raise go through it too: making an `AVAssetWriterInput`
  (`research/2026-11-30/share-export` saw the writer raise between `canApply` and use) and
  the hold frame's label.
- A recording that was never closed gets its length read back from the master
  (`Recovery`), so its clip plays and names its length. `hz recover <folder>` writes the
  missing `summary.json`.

## Nobody was told

On 2026-12-04 the app went at 11:09 and the person found out about an hour later, on
going to stop the recording: the menu-bar item had gone with the app, and nothing else
said so. The work in between was not captured. An app cannot announce its own death, so
the app now leaves a notification with macOS, scheduled 30 seconds ahead, and pushes it
further ahead only while frames keep reaching the movie (`RecordingAlerts`,
`RecordingWatch`). The timing is unit-tested; delivery after `kill -9` has not been
checked on a real recording yet.

## The 2026-12-04 master

A fragmented movie: 263 complete fragments, the file ending exactly at the end of the last
one. 1,316 frames (21:56) are readable; the context log has 1,322 lines, so the last six
seconds were still in the writer when the app went. Nothing in the file needed repair.
