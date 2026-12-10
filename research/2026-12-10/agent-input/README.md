# Telling an agent's input from a person's (2026-12-10)

The question: can a recording say how much of its input came from software (an agent
driving the Mac) and how much from the person? `ContextLog` counts keys, clicks and
scrolls from `CGEventSource.counterForEventType(.combinedSessionState, …)`. The idea
tested was to read `.hidSystemState` beside it and take the difference as software input.

Run on the MacBook, macOS 27, from a terminal that already had Accessibility and
Input Monitoring access. Nothing here was run inside OneHertz.

## What was seen

| How the input is made | `.hidSystemState` counter | `.combinedSessionState` counter | Session event tap |
|---|---|---|---|
| The person's keyboard and mouse | moves | moves | seen, source pid 0, state 1 |
| `CGEvent.post(tap: .cghidEventTap)` | moves | moves | seen, source pid not 0 |
| `CGEvent.post(tap: .cgSessionEventTap)` | does not | moves | seen, source pid not 0 |
| `CGEvent.post(tap: .cgAnnotatedSessionEventTap)` | does not | does not | not seen |
| `CGEvent.postToPid` | does not | does not | not seen |
| Accessibility actions (a background computer-use tool) | does not | does not | not seen |

1. **The counter difference does not work.** An event posted at the HID tap moves the
   hardware counter as well, whatever source state the event was made with (nil,
   `.hidSystemState`, `.combinedSessionState`, `.privateState`). Only session-tap posts
   show as a difference. `probe-run2.txt`: 10 posted each time; the person was typing and
   moving the pointer during the run, which is the extra few keys and clicks in some rows.
2. **Each event says who made it.** In a listen-only tap at the session level, every
   posted event had a non-zero `eventSourceUnixProcessID` and every hardware event had 0
   (`tap-run2.txt`; "posted" stands for any non-zero pid). `eventSourceStateID` is not
   enough alone: a posted event made with a `.hidSystemState` source reads 1, as hardware
   does.
3. **An `NSEvent` global monitor sees the same field** for scroll events (`monitor …
   pid=posted` in `tap-run2.txt`), fewer of them than the tap (1 or 2 of each 10
   zero-distance scrolls). No posted click was sent in this spike, and a global monitor
   does not get keys without permission.
4. **Input sent to one process is invisible.** 30 scrolls and 30 keys through
   `postToPid` moved neither counter and never reached the tap (`topid-run3.txt`,
   `tap-run3.txt`).
5. **A background computer-use tool makes no input events at all.** Driving TextEdit
   through this session's screen-control tool in its background mode (new document, place
   the caret, type 49 characters, select a word, scroll, press Bold) was done entirely by
   accessibility calls: `monitor-run4.txt` and `tap-run4.txt` hold no line, with the
   person away from the keyboard.

## What it means

- Software input that takes the pointer (posted at the HID or session tap) can be counted
  exactly, but only per event, by a listen-only event tap or a global monitor that counts
  hardware against posted. What each needs from macOS is under "What an app with no grants can see" below.
- Software that works through accessibility or `postToPid`, and an agent working in a
  terminal, leaves no input to count. The log already shows it as `changed` over zero
  with `idle` climbing: the screen is busy and nobody is typing. That is an estimate, and
  a video playing looks the same.

## The estimate, on the maintainer's library

`measure.py` over clones of the 54 context logs (41 have `changed`; 28,780 frames):

- 25,353 frames had something happening on screen (the `TimeAway` rule). Of those, 1,614
  came 5 s or more after the last input, 1,255 at 10 s, 940 at 20 s, 773 at 30 s, 466 at 60 s.
- At 10 s the apps in front were two chat apps, a terminal, a design tool, a notes app
  and a browser, in that order of size: where an agent works, and where a person reads.
- `Hands` with `minimumFrames` 10 (`hz hands` on each clone, no master, so no time away
  beyond the lock screen): 26,254 s hands on, 2,526 s hands off (8.8%), in 16 of the 41
  recordings. The largest single stretch, 570 s with a notes app in front and no input,
  may be a person away from a screen that kept animating: the estimate cannot tell.

10 s was chosen because below it a person reading while a page loads is counted; it was
not tuned against any labelled recording, since there is none.

## What an app with no grants can see (`permission/`)

`app.swift` built into a throwaway app bundle with its own bundle id, ad-hoc signed and
started with `open`, so macOS judged it by its own grants: none
(`CGPreflightListenEventAccess` false, `AXIsProcessTrusted` false). `poster.swift` then
posted 10 one-pixel scrolls, 10 F20 keys and 10 presses of mouse button 6, once at the HID
tap and once at the session tap.

| Asked for | Result |
|---|---|
| `NSEvent` global monitor, mouse buttons and scroll | made; saw all 20 scrolls and 19 or 20 of the 20 presses, each marked posted (`run-monitor.txt`) |
| `NSEvent` global monitor, keys | made; no key ever arrived |
| Listen-only event tap, mouse buttons and scroll | made, and delivered nothing (`run-mousetap.txt`) |
| Listen-only event tap, keys | refused: `tapCreate` returned nil (`run-keytap.txt`) |

So with no permission at all an app can count posted clicks and scrolls against hardware
ones through a global monitor. Counting posted keys needs Input Monitoring. Whether
macOS showed its Input Monitoring request when the key tap was refused was not seen: the
maintainer was away from the screen.

The person was away, so no hardware event reached this app; that a global monitor marks a
hardware click as hardware was seen only in the terminal's run above.

## In the app

`PostedInput` (a global monitor for left and right clicks and scrolls) in a dev build,
two short recordings with `poster` running:

- The log's `postedScrolls` counted the poster's scrolls, and `postedBy` named it
  (`["poster"]`). The posted count and `scrolls` (from the system counter) do not land in
  the same frame every time: 8 posted against 6 and 4 total in two neighbouring frames.
- The first recording showed 57 posted scrolls where the poster sent 20. `who.swift`
  (`permission/who-1.txt`, 45 s of the maintainer working): all 108 scrolls came posted
  by a mouse maker's helper process, which sends every scroll of the wheel again; all 22
  clicks came from hardware. So posted scrolls are no sign of an agent on such a Mac.
  `Hands` goes by clicks alone and the log keeps the posters' names.
- A posted left click was not sent: it would have clicked wherever the pointer was. That
  the monitor reports posted button presses was seen for mouse button 6 in the throwaway
  app only.

## Not checked

- A screen-control tool with the whole screen (the kind that moves the real pointer):
  which tap it posts to. The table covers both, but no such tool was run.
- A global monitor inside OneHertz itself, over a day of recording: what it costs, and
  whether it keeps being called while the app has no window.
- Remote-control and assistive software (screen sharing, a keyboard remapper, dictation),
  which also post events and would count as "posted".

## Files

`probe.swift` posts zero-distance scrolls and F20 keys through every source and tap and
prints both counters (its "baseline 0.4 s" label is wrong: every wait in run 2 was
1.5 s; a first run with 0.4 s waits read the counters before they had moved and is not
kept). `tap.swift` tallies events by type and origin from a tap and a global monitor;
it reads no key codes and no positions. `monitor.swift` logs both counters twice a second.
`topid.swift` posts to one process. `measure.py <folder of logs>` counts frames by how long
after the last input they came; its output names the recordings and is not kept. The output files are created new; nothing is deleted
or overwritten.
