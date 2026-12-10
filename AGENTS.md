# onehertz

A native macOS recorder that takes one full-resolution screen capture per second and
encodes it straight into a movie, with context about what was on screen. The reference
point is Hustl, which stores a PNG per second and encodes afterwards.

## Commands

- `swift build` builds the `OneHertzCore` library and the `hz` command.
- `swift test` runs the unit tests (Swift Testing).
- `swift run hz record --seconds 10 --out <new folder>` records the main display.
  `--pause-at N --pause-for N` pauses it once on the way, to check pausing.
- `swift run hz export <folder> --fps 60` makes a playback copy without re-encoding.
- `swift run hz export <folder> --share` makes a small 1080p H.264 copy to share
  (`--speed 60|120|240|480`, `--height`, `--quality`).
- `swift run hz session <folder> <folder>…` makes one share copy of several recordings, in
  the order given, as a new file in `~/Movies/onehertz/Sessions/` (or `--out`).
- `swift run hz recover <folder>` writes the `summary.json` a recording never got because
  it was not closed (the app quit, the Mac lost power). It reads the master, never writes it.
- `swift run hz hands <folder>` prints the estimate of a recording's hands-on, hands-off
  and away time (`Hands`), with each hands-off stretch.
- `script/build_app.sh [--run]` builds the dev menu-bar app ("OneHertz Dev", bundle id
  `design.kelsy.onehertz.dev`) into a new `dist/OneHertz-<time>/OneHertz.app` and signs it
  with the identity in `.local/signing-identity` (git-ignored; a local development
  certificate, so the Screen Recording grant survives rebuilds). It never reuses or
  replaces an earlier build; old builds in `dist/` are the maintainer's to remove. It
  embeds `Sparkle.framework` from the SwiftPM build and signs it inside out (helpers,
  framework, app; never `--deep`). It
  compiles `Sources/OneHertzApp/AppIcon.icon` into the bundle with `xcrun actool`, so it
  needs Xcode, not only the Command Line Tools. CI runs it on the debug build after the
  tests.
- `script/release.sh` makes a public release: `build_app.sh` with `ONEHERTZ_RELEASE=1`
  ("OneHertz", `design.kelsy.onehertz`, Developer ID, hardened runtime, no local paths in
  the bundle, the update feed URL and EdDSA public key in Info.plist), then a signed,
  notarized and stapled `OneHertz.dmg` and an EdDSA-signed `appcast.xml` in a new
  `dist/release-<version>-<time>/`. Its release note is the version's section of `CHANGELOG.md`. It publishes
  nothing. See `docs/RELEASING.md`.
- `script/make_dmg.sh <OneHertz.app> <new folder>` makes the disk image with its designed
  window (background drawn by `script/dmg_background.swift`, layout by a pinned dmgbuild
  run through `uvx`, which needs uv). `release.sh` calls it; run it alone to see a change.
- `swift run OneHertzSnapshots <new folder>` draws the app's views offscreen (the menu panel's
  scenes and the window's `workspace-*` scenes: all three layouts, no selection, several clips selected, a filter, an app filter and
  a filter with no match, a recording, Preferences, an empty library, the list layout), in the light
  and dark appearance, into `full/` (PNGs) and `look/` (small JPEG review copies), and
  writes `labels.txt` with the text a person would read. It makes its own scratch library
  of tiny synthetic recordings in `library/`. An existing folder is an error. It never
  plays, records or reads the real library.
- `script/export_public.sh <new folder> --author "..."` makes the scrubbed one-commit copy
  for the public repository (with `--onto <public repository>`, the next commit on top of
  its history), and `script/check_public.sh <folder> [--history]` looks for
  private or personal data in any folder. Neither pushes anything.

## Never delete, never overwrite

A test harness that removed "its old output" once erased a folder of originals. In this
repo:

- No code deletes or overwrites a file. Every output is created new, and an existing
  path is an error. `noCodeInThisPackageDeletesOrOverwritesFiles` fails the build on
  `removeItem`, `moveItem`, `cancelWriting`, a `write(to:` without `withoutOverwriting`
  and similar.
- New spikes and harnesses live in the scratchpad and run from it, with explicit output
  paths, and follow the same rule. The 2026-11-18 research sources predate it:
  `Spike2.swift` and `master-bench/tools/` delete or overwrite their outputs. Read them;
  do not run them.
- Source material (captures, exports) is locked with `chflags -R uchg` before anything
  reads it.
- A session's sidecar is a new file beside a session the same run has just made, written
  with `withoutOverwriting`.
- The two writes into existing files are in `script/release.sh`, each into a file that
  same run has just made: `stapler staple` adds Apple's notarization ticket to the disk
  image, and Sparkle's `sign_update` adds its EdDSA signature to `appcast.xml`.
- `OneHertzSnapshots` sets made-up creation and modification dates on the scratch masters
  it has just written, so its pictures show the same days every run. It changes no content.

## Privacy and the public copy

This repository is private and keeps its full history. A public copy is a separate
repository made by `script/export_public.sh`: a fresh one-commit history with research
paths replaced by placeholders, checked by `script/check_public.sh`. So:

- Nothing personal goes into tracked files, commit messages or PR text: no names, home
  folder paths, machine names, email addresses, team ids or signing identities. Say "the
  maintainer", `<local path>`, `<owner>`. The one name that is public is the license
  holder's, in `LICENSE` and as the author of the public copy's commit, and it goes
  nowhere else.
- Personal values live only in git-ignored `.local/`: `signing-identity`,
  `release-identity` (the Developer ID name holds the team id), `public-repo`, an optional
  `update-feed-url`, and `private-words` (the names `check_public.sh` must never find).
  Notary credentials stay in the keychain under `onehertz-notary`, and the update signing
  key under Sparkle's keychain item, account `onehertz`. The feed URL and public key reach
  only release builds, through `release.sh`, never a tracked file.
- Strings meant to be public that look personal (the bundle id on the maintainer's own
  domain) go in `script/public-allow.txt`; paths that must not be exported go in
  `script/public-export.exclude`.
- A public release carries no path from the machine that built it: no
  `source-root.txt`, a stripped binary, and `release.sh` fails if the bundle holds `$HOME`,
  or if anything in the finished, mounted disk image names `$HOME`, the checkout or `/Users/`.

## How the recorder works

- Capture: a ScreenCaptureKit stream on the main display at its pixel size, 10-bit 4:4:4
  (`xf44`), stream colour space Display P3. The stream never writes: it keeps the newest
  frame, and a one-second tick writes whatever is newest. So the master has exactly one
  evenly spaced frame per second, and a still screen repeats its last frame.
- Pause: `ScreenRecorder.pause()` stops the capture stream (nothing is captured, and macOS
  shows no recording) and keeps the movie open; `resume()` starts a new stream into the
  same master. The master holds no gap: `TickTimeline` lands the first frame after a pause
  one second after the last before it, as across a sleep, so a pause shows only in
  `context.jsonl`: `wall` jumps, and the first frame after it carries `paused`, the
  seconds paused (the one place a pause's length is kept; it never leaves the
  recording's folder). A stream the recorder stopped itself is kept as
  `retired` so what it still reports is not taken for an interruption. `resume()` throws
  when the display is gone or no longer the movie's size, and the recording stays paused
  for `stop()` to close. A kill during a pause costs the seconds before it that were not
  yet in a fragment. In the app, `RecorderModel.togglePause` (the `PauseButton` beside
  Stop Capture in the sidebar, the strip and the menu-bar panel; no shortcut) moves between
  `.recording` and `.paused`. Paused, the stop alarm is taken back and the watch is gone,
  as before sleep, so 30 s without a frame stops nothing; Resume starts a new watch at the
  frames saved so far and arms the alarm again. `PauseClock` keeps `elapsed` to recorded
  time. A pause or resume waits for the one before it (`pauseStep`); a resume that fails
  closes the recording with the reason. ⌘R and Stop Capture close a paused recording.
  The menu-bar item's dot is orange (`MenuBarBadge.Dot.paused`) with the clock standing
  still. A forgotten pause loses the same hours as a recording that stopped by itself, so
  `armPauseReminders` schedules three notifications with macOS when a pause begins
  (`PauseReminder.delays`: 10 minutes, half an hour, an hour; a fixed few, since nothing
  could take back a repeating one after a kill), taken back at Resume and Stop. Whether
  one reaches the screen has to be checked by hand: pause a recording in a built app and
  wait ten minutes. Measurements:
  `research/2026-12-09/pause-resume`.
- Master: `master.mov`, hardware HEVC Main 4:4:4 10 at quality 0.75 (falls back to
  4:2:2 10, then Main, by probing the encoder), keyframe every 60 frames, no frame
  reordering, real-time timeline, written in 5-second fragments so a kill keeps all but
  the last few seconds. The Main fallback's colour is unverified and `session.json` says so.
- Colour: the `xf44` buffers arrive untagged and are BT.601 matrix, full range (measured,
  see `research/2026-11-18/live-spike/Spike3-results.txt`). The master is tagged
  P3-D65 / sRGB / BT.601. Do not "correct" the matrix to BT.709.
- Context: `context.jsonl`, one line per frame with the frontmost app, idle seconds, input
  counts and `changed`, about how many pixels changed since the previous frame
  (`ScreenChange`: the luma plane at every fourth pixel across and down, a change over
  24/255; 0 for a repeat; the recorder keeps those samples of the last frame written,
  1.8 MB at 5K, never the frame: a held frame is an 88 MB surface out of the capture
  stream's pool), and `title`, the front window's title (the frontmost app's
  first named layer-0 window in the on-screen list, trimmed, at most 200 characters; for a
  browser, the page title; a repeated frame with the same app in front keeps the last
  title rather than asking the window server again), and, in the app, `postedClicks`,
  `postedScrolls` and `postedBy`: how many of the frame's clicks and scrolls software
  posted, and the names of the processes that did. `PostedInput` counts them from an
  AppKit global monitor, which reports each event's posting process (0 for hardware) with
  no permission from macOS; it reads the event's type and that field only. `RecorderModel`
  starts it with the first recording; `hz` runs no `NSApplication`, so its logs have none.
  Keys are not told apart (that needs Input Monitoring), and software working through
  accessibility posts nothing. Posted is not always an agent: a mouse maker's helper posts
  every scroll of the person's wheel again, hence the names. No typed text or URLs. Titles are logged by default so the
  maintainer can see later what a clip was about; they stay in the recording's folder on
  this Mac and never go into anything shared (a share copy is only the picture; a summary
  for others names apps only). `SessionContext.usedApps` is which apps a recording used:
  every app in front for 60 s or more (`usedSeconds`) and always the top app, so a clip
  under a minute, or one spent hopping, still has one; names only. `ScreenRecorder.Options.logsWindowTitles` turns them off
  ("Log window titles" in Preferences). `SessionContext` sums a log per app and per window,
  leaving out the lock screen, OneHertz itself and idle of two minutes or more: `line`
  ("Figma · Menubar UI") for this Mac's own list, `shareableLine` (app names only) for
  anything shown to others. Measurements: `research/2026-12-01/window-titles`.
- Time away: `TimeAway` finds what share copies leave out: two minutes or more with no
  input and nothing happening on screen, plus every frame with `com.apple.loginwindow` in
  front (locked). A change counts as something happening only with another within 20
  frames, so the once-a-minute menu-bar clock does not. Recordings from before `changed`
  are judged by frame size from the master's index (over 2,000 bytes at 5K, scaled by area;
  a keyframe and the five frames after it unread). It reads the log and the index, never
  the frames. Measurements: `research/2026-12-01/time-away`.
- Hands: `Hands` estimates how much of a recording the person drove (`on`), how much went
  on without input (`off`) and how much was away, from the log alone. In each run of 10
  frames or more without keyboard or pointer input (`Hands.minimumFrames`), the frames
  from the first with something happening on screen (the `TimeAway` rule) to the last are
  hands off; time away and the lock screen are away. It is an estimate and the app says
  so: software that drives the Mac through accessibility, or works in a terminal, sends no
  input events, so the log cannot tell an agent from a video playing. The one counted
  kind is `agent`: frames with a posted click and no hardware click, and the frames
  between two such at most 10 apart with no hardware click (`Hands.agentFrames`; clicks
  only, since a mouse helper posts scrolls; nothing for logs without `postedClicks`), shown
  as an "Agent input" row only when there is some. Posted keys count as the person's. `offApps` names up to three apps in
  front while hands were off (names only). A log from before `changed` gives nil.
  `RecorderModel.readDetails` reads it with a clip's context (`ClipDetails.hands`, part of
  the clip's stamp), and the inspector shows `HandsSection` under the info tiles: a strip
  the length of the recording, the totals and a line on what the estimate rests on
  (`HandsText`; the heading is "Hands", since the overview has an "Activity" chart).
  Measurements: `research/2026-12-10/agent-input`.
- Playback: `hz export` re-times the same compressed frames to 60 or 120 fps. Two things
  a copy needs beyond timing (`research/2026-11-30/playback-copies`): the master's
  keyframe flags, which `CMReadySampleBuffer(dataBuffer:…)` drops and `Retimer` sets again
  on the rebuilt buffer, and the full-rate playback metadata, without which QuickTime
  Player and Photos play a movie of 85 fps or more as a slow-motion clip (seen to work in
  QuickTime Player; Photos is unchecked). The app does not play a copy that lacks the
  metadata; it makes the next numbered one.
- Sharing: `ShareExporter` decodes the master and encodes it again as 1080p H.264 High,
  8-bit 4:2:0, limited range, quality 0.56, a keyframe every two seconds, in
  `share-<height>p-<speed>x.mp4`. It is always 60 fps, under the 85 fps at which Apple's
  players slow a movie down, so speed is a frame step: 60x keeps every frame, 120x, 240x
  and 480x every second, fourth and eighth. The reader is asked for limited-range 4:2:0
  and the writer's settings say BT.709 / sRGB / BT.709, which makes AVFoundation convert
  the P3 pixels; `shareCopyConvertsDisplayP3ToBT709` holds it to 3 levels. It leaves out
  time away and puts a one-second `HoldFrame` (the frame before, darkened, "+27 min") at
  each gap of two minutes or more. Its description says "time away left out"; a share
  copy without those words predates this and is not played (MPEG-4 keeps a description
  but drops QuickTime metadata keys). There is no AV1
  encoder on the Mac. Faststart (`shouldOptimizeForNetworkUse`) stays off: it leaves a
  staging file as large as the movie beside every output. Measurements:
  `research/2026-11-30/share-export`.
- Sessions: `ShareExporter.export(sources:)` makes one share copy of several recordings in
  the order given (a copy of one recording is the same code with one source). A straight
  cut at each join, nothing shown there; one speed throughout, the frame step running
  across the joins; each recording's time away left out and marked as in its own copy.
  The copy has the first recording's shape, and a recording of another shape
  (`isSameShape`, 1 %) is fitted inside it with black bars (`AVVideoScalingModeResizeAspect`,
  set only when a shape differs: with one shape the picture is stretched the last pixel to
  the copy's even size, as before). Masters are only read; nothing is merged or appended.
  The file goes to `RecordingLibrary.sessionsFolder` (`Sessions/` beside the recordings,
  which holds no master and so is never listed as a recording), named by `sessionName`
  for the first recording, the count, height and speed, with the next free number. In
  the window a day's heading carries `SessionButton`, a bordered capsule that says what
  it makes ("One Video · 10 clips → 1 min at 60×": the heading's own time is recorded time, this is
  how long the video plays; an estimate from the recorded lengths less
  measured time away; it steps down to "One Video", then its icon), when
  `SessionText.recordings` finds two or more closed recordings among the clips under it
  (the filtered ones when a filter is on, folded short clips included, oldest first);
  a list sorted by length or size has no days and so no button. `RecorderModel.makeSession`
  makes the copy at `playSpeed`, one at a time (`sessionExport`, shown on the heading as
  "Making one video… 40%"; it is not part of the derive key, so its progress re-derives
  nothing), then shows the file in Finder. Clips are also picked by hand: a ⌘-click
  adds or removes a clip and a ⇧-click selects from the last clicked clip to this one in
  the order shown (`WorkspaceSelection`, a set of ids and the range's start; the keys are
  read from the click's event in `WorkspacePanel.click`; no ⌘A). With two or more selected,
  `SeveralClips` is what the inspector (`SeveralClipsInspector`) and the bar
  (`SeveralClipsBar`) show in place of one clip's: "3 clips · 1 h 42 min", the speed, the
  clips in the order the video plays them, and one "Export as One Video" that calls the
  same `makeSession`; no player. A selected recording that is in progress, or has no
  length to read, stays selected and is left out ("3 clips · 2 can be exported"), and
  under two usable clips the button is off. It works across days and in a list sorted by
  length or size. A session file gets a sidecar, the same name with `.json` (`SessionRecord`: version, the
  source recordings' folder names in play order, speed, height, made, video seconds,
  recorded seconds; no paths, titles or app names; created new, never overwritten),
  written by `RecorderModel.makeSession` and `hz session` after the export. It stays on
  this Mac and no share copy refers to it. `RecordingLibrary.sessions(in:)` lists the
  files in `Sessions/` (one with no sidecar from its name; unfinished or unreadable ones
  skipped), read by `refresh()` into `RecorderModel.sessions`, never in a view body. With
  a date sort each session is a `SessionRow` at the head of the day of its first
  recording, newest first, with Play (the default player, `openSession`) and Show in
  Finder; none in a flat sort or the menu-bar panel, and with a filter on only if one of
  its clips is listed under that day. A click on a session row selects it in place of any
  clip (`WorkspacePanel.selectedSession`, the row's id; a clip click or Escape lets go) and
  the inspector becomes `SessionInspector`: "10 clips · 60×", when it was made, a Recorded
  tile (the clips' recorded time) beside a Plays tile ("1 min 4 sec at 60×"), the height
  and size, Play and Show in Finder, and the clips in play order from the sidecar and the
  clips already listed (one not listed by the moment its folder name gives); a file with
  no sidecar says so. It opens no file, makes no player, and there is no selection bar for
  it. `SessionPlacement.rows` runs inside the derive and
  `sessions` is part of the derive key (`aMadeVideoJoinsTheKeyButSelectionStillRunsNoPass`).
  When `SessionMatch.existing` finds a session whose sidecar sources are exactly these
  clips in order at the current speed, the heading's button, the inspector and the bar
  read "Open One Video" and play that file instead of making another; a file with no
  sidecar never matches.
- Pictures: a recording's card shows `Thumbnail.image`, one frame of the master decoded by
  `AVAssetImageGenerator`, 640 px on its longer side unless asked otherwise, 8-bit Display
  P3. It asks for `Thumbnail.representativeSecond` (the middle of the longest stretch that
  is not time away) and takes any frame within 30 s, so decoding always starts at a
  keyframe. The live preview is `ScreenRecorder.preview()`: the newest captured frame,
  taken under the recorder's queue and converted off it by `FramePreview`
  (`VTPixelTransferSession`, by the frame's own BT.601 tags, to 480 px wide in Display P3).
  Neither ever enlarges. Both are made in memory on each call; nothing is written to disk
  or cached. Measurements: `research/2026-12-01/previews`.
- Not closed: a recording without `summary.json` whose master has stopped growing was cut
  off. The master is fragmented, so all but its last few seconds play as they are.
  `Recovery.summary` reads the frame count and length back from the master's index and the
  log; the app keeps that in memory and shows the clip like any other, and `hz recover`
  writes it as a new `summary.json` (never for a master that changed in the last minute).
  Its `interruption` says it was not closed cleanly.
- Told when it stops: a recording the person did not stop must not end in silence (one did,
  and an hour of work went unrecorded). `RecordingAlerts` posts macOS notifications with a
  sound. `announce` is for a recording cut short while the app lives. The stop alarm is for
  when it does not: a notification scheduled 30 s ahead under one identifier and scheduled
  again, at most every 5 s, only when the frame count has grown (`RecordingWatch`), so a
  crash, a kill, a hang or a recorder that stops saving frames lets macOS deliver it. It is
  taken back on stop and before sleep. 30 s without a frame also stops the recording with
  that reason. With notifications turned off none of this reaches the person, so a
  recording shows a notice; `RecorderModel.checkAlerts` reads the setting from macOS at the
  start, every 5 s of a recording, when the app becomes active and at the stop
  (`RecordingAlertText.notice`), never from what the first request returned: the person
  changes it in System Settings while the app runs. At launch `RecordingLibrary.cutOff` finds the newest recording left open and
  the notice says when it ends, once per recording (`reportedCutOff` in user defaults).
  Notifications need an app bundle (`SystemAlerts.isAvailable`); `swift run`, the snapshot
  tool and tests get `NoAlerts`. Whether the alarm reaches the screen after a kill has to
  be checked by hand: start a recording in a built app, `kill -9` it, wait 30 s.
- Overview: `UsageStats` turns the listed recordings (start, length, size, measured time
  away; no file is opened) into totals, the last 14 days, an hour-of-day histogram and a
  streak, splitting a recording hour by hour so one across midnight counts on both days.
  `OverviewStrip` shows it above the clips, in the same scroll: closed, one row (today, the
  last 7 days, the streak, a bar a day); the chart button, ⌘I or a click opens the rest in
  place (totals, time of day, apps in front). Open or closed is kept per host
  (`overviewOpenInMenu`, `overviewOpenInWindow`). The per-app totals are the one part that
  reads files: `RecorderModel.readAppTotals` sums each closed recording's `SessionContext`
  when the details first come into view, in memory, app names only (never window titles).
- Copies: `RecordingLibrary.Copy.Kind` is `.original(framesPerSecond:)`
  (`timelapse-<fps>fps.mov`, as large as the master) or `.share(speed:height:)`, and the
  file name carries it. A new attempt gets the next free name (`-2`, `-3`); nothing
  replaces an unfinished or outdated copy.
- Menu-bar item: `MenuBarBadge` draws "● Rec" or a red dot and the elapsed time as one
  non-template `NSImage` whose drawing handler picks colours for the menu bar's appearance.
  Its text is measured and drawn under `Guarded`, with the one font `MenuBarBadge.heldFont`
  keeps (see Conventions: a new font at every draw is what made Core Text raise, and the
  item is redrawn every second of a recording); with no font or a failed layout it shows
  the dot alone.
  A SwiftUI label keeps only one Text and one Image (a Shape or Circle is dropped, a symbol
  loses its colour, Text loses `monospacedDigit()`), and `.accessibilityLabel` / `.help` on
  it are ignored; the image's `accessibilityDescription` is what VoiceOver reads
  (`research/2026-12-01/menu-bar-item`).
- App: `RecorderModel` drives both the menu-bar item and a control window that opens at
  launch, on reopen (a crowded menu bar, the notch or Bartender can hide a new item), from
  the window button in the menu-bar panel (⌘O, `MenuActions.openWindow`) and when a notice
  needs a look. The window is the three-column workspace; the menu-bar item's panel is
  still the two-pane `MenuPanel` (`MenuPanel.Host.menu`, 584 x 470 pt), described after the
  workspace. `WorkspaceView` reads `RecorderModel` and hands plain values to
  `WorkspacePanel` (the same `CaptureState`, `Clip`, `ClipDetails`, `MenuSettings` and
  `UpdateState` as the menu, plus `WorkspaceSelection`, `WorkspaceLayout`, `ClipPlayback`),
  which lays out the toolbar (`WorkspaceToolbar`: sidebar and inspector toggles, the filter
  field, sort, Show in Finder), the sidebar (`WorkspaceSidebar`: the capture state, preview
  card, Record / Stop Capture, the overview and display in a "Stats & Display" popover,
  and Preferences in place of the sidebar's body), the clips (`WorkspaceClipsPane`) and the
  inspector (`ClipInspector`, with `InspectorPlayer`). With the inspector hidden a
  `SelectionBar` under the clips takes the selected clip's speed, Export, Inspect and
  icons; with the sidebar hidden a compact `WorkspaceStrip` under the toolbar keeps Record
  and the state. Its "Stats & Display" is a quiet-filled button (an "on" fill while open)
  and the popover is anchored to that button, in the labelled and the icon arrangement;
  `showsDetails` lives in the strip, outside the `ViewThatFits`, so a resize keeps it. The window opens at 1240 x 820 and its frame is autosaved as
  `OneHertzWorkspace`. Its smallest size is 440 x 560 whatever is shown, and the panels
  answer the width. The two kept settings are what the person wants; what is drawn is
  `WorkspaceLayout.fitted(to:)` that width, so the centre column is never under
  `WorkspaceMetrics.centreMinimumWidth` (440, one card of 200 plus margins): with the
  sidebar (258) and inspector (300) both wanted, the inspector gives way under 998 (the
  selection bar stands in) and the sidebar under 698 (the strip); wanted alone, the
  inspector holds to 740. Widening brings back what was wanted, a resize writes no setting,
  and a panel the person closed stays closed at any width. A toggle goes by what is drawn:
  opening a panel the window has no room for grows the window to fit it, as a Finder window
  does (`WindowReach.widen`; the left edge stays unless the screen ends, never wider than
  the screen, nothing in full screen). The panel keeps the width only as the last breakpoint
  passed (`WorkspaceLayout.step`), so a drag redraws it when a column comes or goes, not at
  every point. A column that comes or goes slides at its full width past the window's edge
  (`.move` on the sidebar and the inspector) while the centre takes the room, the selection
  bar slides off the bottom and the strip fades on the centre's moving edge (an offset of
  the sidebar's width: a view that arrives is laid out where it will end, and a strip that
  only faded stood over the sidebar still sliding out), all on `Motion.column` (an ease-out with
  no ease-in, 0.42 s; `research/2026-12-10/panel-motion`), set by one `.animation` on the
  columns for a change of `shown`. Each sliding part is a `geometryGroup` (`movesAsOnePiece`),
  so its insides are placed once and only the whole moves: without it a button's words
  stood apart from the button on the way in, and a `transaction` that took the animation
  from the insides took it from the slide too. Nothing animates with Reduce Motion on or while the
  person drags the window's edge (`WindowReach.isResizing`). `WorkspaceTypesTests` holds the fitting; the `workspace-fit-bar` and
  `-fit-strip` scenes draw every column wanted one point under each breakpoint. Both bars
  (`SelectionBar`, `SeveralClipsBar`) draw `.raisedBar()`: a `Palette.raisedBar` fill, a
  1 pt top edge and an upward shadow, over the whole height the panel gives the bar
  (`maxHeight: .infinity` before it; without that the surface was a band as tall as the
  controls with canvas above and below), with filled and outlined icon buttons;
  `WorkspaceMetrics.selectionBarHeight` is 60. Nothing
  squeezes: the selection bar, the toolbar
  and the strip each step down through ordered arrangements in a `ViewThatFits`, widest
  first. The bar (`SelectionBar.Arrangement.ordered`) drops the metadata line, then turns
  the speed control into a menu, then Inspect and Export / Open into icons, and cuts only
  its title column with an ellipsis; its speed control takes its own width (a fixed one let
  its segments run under the next button). The toolbar narrows the filter field, then
  Finder and sort lose their words, then the title goes. The strip cuts the display name,
  then "Stats & Display" becomes its icon. `WorkspaceResponsiveTests` holds the order and
  that the narrowest step of each fits the smallest centre column; the `workspace-w440` to
  `-w760`, `workspace-bar-min`, `-bar-900` and `-all-min` snapshot scenes draw them. In
  the window a click selects a clip (⌘-click and ⇧-click select several, see Sessions) and a
  double-click plays its share copy; Escape clears the filter's text, then the chips, then the selection. There is
  one share speed for every clip (`MenuSettings.playSpeed`, set from the bar or a tile).
  The inspector plays the share copy of that speed inline and makes one first when there is
  none; it never plays the 1 fps master. For this app's own recording in progress it draws
  the live preview instead, through `Clip.livePicture` read by `ClipPicture` inside
  `InspectorPlayer`'s still picture (no player, no play button, no read in the panel;
  `theInspectorOfTheRecordingInProgressDrawsTheLivePictureInItsLeaf`). A clip's search text holds its `usedApps`
  (`ClipDetails.apps`, read with its context line, in memory), so a filter by an app's name
  finds every clip that used it, not only the ones it led. Each row of the overview's "Apps
  in front" (the sidebar and the strip's popover; not the menu-bar panel, which has no
  filter) is a button that toggles that app's filter chip, and every row whose app has a
  chip is marked. `OverviewDetails` compares `filteredApp` (a `Set<String>`) and never the
  `setFilter` closure. `ClipFilters` holds the chips: apps (an exact name in `usedApps`,
  never a substring, so a Code chip does not find Xcode), day (Today, Yesterday, Last 7
  days, from `Recording.created` against the key's start of today), length (Under 1 min,
  1–30 min, Over 30 min, from the summary's seconds; none for a recording in progress),
  display (`displayName`; the menu has a Display section only with two or more names),
  the states Has copy and Not closed (also cut short), and agent input
  (`hands.seconds(.agent) > 0`). Each kind is ORed inside itself, kinds are ANDed, and
  the text field, still the substring match, is ANDed in; the row's order is apps, day,
  length, display, states, agent input. The chips sit in a row under the clips header only while
  one is on (an × per chip, "Clear All" from two, scrolling sideways), and a "Filter" menu
  at the header's right offers them all. Chips are kept for the session only, are part of
  the derive key (a toggle is one filter pass and no new `Base`;
  `aChipToggleMakesOneFilterPassAndNoNewBase`) and ask for every recording's context once,
  as a search does; day and length chips alone ask for none (`ClipFilters.needsContext`). A listed app that no clip had in front for a minute finds none.
  Export is `RecorderModel.make`: it makes the copy
  and opens nothing, refuses while any copy of that recording is being made, and the
  button then reads "Open 120×" and plays it with `play`. The filter reads context only
  (`wantContext`, counted by `pictureReads`, never a thumbnail), and "Clear Filter" empties
  it. "Show in Finder to Delete…" reveals the recording's folder; nothing is deleted. A new
  recording's `session.json` carries `displayName`, the display's name, for this Mac only
  (never in a share copy or a fixture). The sidebar's and inspector's visibility are kept
  in user defaults (`workspaceShowsSidebar`, `workspaceShowsInspector`); the selection is
  not. Shortcuts: ⌘B sidebar and ⇧⌘B inspector (the toolbar toggles), ⌘F filter (the toolbar),
  and ⌘R Record, ⌘, Preferences, Escape and ⌘Q (`WorkspacePanel`'s hidden buttons, so they
  work whatever is hidden). Each is bound once; `WorkspaceShortcutTests` checks it in the
  scenes and in the source. A shortcut's action only names its key to `WorkspaceKeys`
  (`keys.press(.sidebar)`), and every pass of `WorkspacePanel.body` sets what the keys do:
  a `keyboardShortcut` was seen to run a button's action from an earlier pass, with that
  pass's values, once text had been typed in the filter
  (`research/2026-12-09/stale-shortcuts`). Escape is not a button: `EscapeKey` reads it
  where key presses enter the app, for its own window only.
  Playing in the window: the round button on a grid card plays the share copy in the
  card's picture (a card with no copy makes one first and does not play it). Only the
  button takes the press, which also selects the clip; two quick presses of it are play
  and pause, not the card's double-click. One movie plays at a time across the cards and
  the inspector (`PlaybackFocus`; `oneMovieAtATime`). No player exists until play is
  pressed, and never two on one file (the inspector lets go when a card takes the focus;
  `aCardPressWithTheInspectorOpenLeavesExactlyOnePlayer`). A card's player is released when
  its card scrolls away, the list changes (filter, sort, layout), its copy changes, an
  export starts, the window closes or is hidden or covered (`WindowVisibility`,
  `WindowClosing`); the inspector's is released after 30 s paused with the pointer
  elsewhere (`InspectorPlayerModel.releaseAfter`), and the next Play starts from the
  start. List rows do not play inline. `CardPlaybackTests` and `WorkspacePerfTests` hold
  these.
  Costs a change must keep (the maintainer measured them; the tests count the work):
  selection, hover, Preferences and a claim of the playing focus do not re-derive the clip
  list. `WorkspaceDerivedCache` holds the sorted clips, the day sections and the overview
  and runs again only for a new key: the recordings, one stamp per clip (picture, context,
  display name, used apps, export kind and fraction), sort, primary, query, unfolded days, the start
  of today (not the moment) and the calendar (`selectionPreferencesAndPlayingStateRunNoPass`,
  `theKeyFollowsTheDayNotTheMoment`). Hover is local to the card (`pointerIsOver`). A search
  asks for every recording's context once, when the filter (text or chips) goes from empty to used, and
  later only for new recordings (`WorkspacePanel.contextRequests`); a keystroke filters
  search text built once per unfiltered list (`WorkspaceDerivedCache.Base`;
  `sixKeystrokesMakeOneBaseSixFiltersAndOneRoundOfAsks`). Finished context reads are
  published in batches, one per 250 ms or at once when a card is waiting
  (`aSearchPublishesItsContextReadsInBatches`). `refresh()` examines each copy once:
  `Recording.playableURLs` comes from the one `copies(in:)` pass
  (`aRefreshExaminesEachCopyOnceAndPlaybackStillAnswers`). The picture queue serves the
  newest wanted clip first, and a clip leaving the view drops its queued read with
  `unwant`; a read already running and a search's context read are kept
  (`theClipAskedForLastIsReadFirst`, `anUnwantedQueuedClipIsNotRead`). App totals are read
  only when the overview comes into view (`wantOverview`), not at launch. The sidebar's
  live leaf reads nothing while the window is hidden. Two costs remain: an export progress
  report still re-derives the list, and `refresh()` still reads the library on the main
  actor. `WorkspaceLiveTests` evaluates every value the panel builds in the four
  layouts and expects no per-second read. Panes set type with `paneFont` and
  `paneMonoFont` (`PaneFont.swift`): the file guard's ban on `system(` also catches
  SwiftUI's sized system font.
  The menu-bar panel (`MenuPanel`) has two panes, and in `.window` (`MenuPanel.Host.window`,
  which only the snapshot tool and tests still draw) that is its smallest size and it grows
  with the window, the clip grid adding columns. The left pane (`CapturePane`) has the
  state, a preview card, Record / Stop Capture, the display picker
  (`ScreenRecorder.Options.displayID`, kept in user defaults; the main display when the
  chosen one is away), and "Every 1 second" (fixed: the product is named for 1 Hz): capture
  facts only. Speed, the share-copy speed a click plays (60x unless changed), is a menu in
  the clips header after sort ("Play at 60×"); what follows the fixed controls there steps
  down in a `ViewThatFits` and never drops the count and size: "60×", Finder as its
  icon, the CLIPS title gone (what the 584 pt panel shows), and last the summary
  shortened to "128 · 12.34 GB" (`ClipsPane.shortened`). The preview card and the footers state no speed
  or copy length (`SpeedLivesWithTheClipsTests`); the sidebar's footer is the masters'
  size and Quit. The display is a picker only
  when there is something to choose (idle, more than one display); otherwise
  `DisplayButton` is the display's name as plain text, with no box. Beside Pause or Resume
  the stop button says "Stop" when "Stop Capture" does not fit with its margins
  (`RecordButtonStyle.shortTitle`, a `ViewThatFits` inside the one button); VoiceOver
  still reads "Stop Capture". The preview card shows the
  newest frame (`ScreenRecorder.preview()`, every 2 s) only while recording, and is made
  only while the window or the menu-bar panel is on screen (`WindowVisibility`, from the
  window's occlusion state; a recording runs all day with both closed); at rest it is
  a drawing of the display, never a live capture. The gear (⌘,) swaps the left pane for
  `PreferencesPane`: Appearance (Auto / Light / Dark, `NSApp.appearance`), Open at Login
  (`SMAppService.mainApp`, only from an app bundle), Show in Dock and Show in menu bar
  (`Presence`, kept as `showsInDock` / `showsInMenuBar`; Dock off and menu bar on unless
  changed; the last one on cannot be turned off, and its checkbox is disabled with a line
  saying why; `AppDelegate.applyPresence` sets the activation policy at launch and on a
  change and brings an open window back, `MenuBarExtra(isInserted:)` follows the menu-bar
  setting, and the app never quits when its last window closes; `ONEHERTZ_SHOW_IN_DOCK=1`
  shows the Dock icon for that launch without writing the setting; `LSUIElement` stays
  true in Info.plist, a runtime `.regular` policy still gives the Dock icon), Log window titles
  (`Options.logsWindowTitles`), Sparkle's automatic checks and the update status. The
  right pane (`ClipsPane`) reads `~/Movies/onehertz` and only reads: every recording as a
  `ClipCard` (grid) or `ClipRow` (list), kept in user defaults. A clip shows a picture
  (`Thumbnail`) and `SessionContext.line`, read when the clip comes into view
  (`RecorderModel.want`), two at a time, after its time away is known, at most three tries
  a launch, the 96 most recently shown pictures kept. A card leads with what was on screen
  (`Clip.headline`); the one thing on its picture is how long the recording ran
  (`recordedLength`, not the copy's length); the line under it is the time and what it is doing (`Clip.detail`),
  then `Clip.tags` drawn by `ClipTags`: an orange "not closed" or "cut short", and a blue
  tag for each copy that exists (`Clip.made`, also ticked in the share menu; a narrow card
  shows "3 copies"). The picture's badges are overlays on a fixed frame: laid out with the
  filling picture they were pushed past its edges and cut off. Size and the copy's length are in the help. `ClipSort` (newest,
  oldest, longest, largest; kept in user defaults, a recording in progress always first)
  orders the list in `MenuPanel`, from the sort menu in the clips header. By date,
  `ClipSection` puts the clips under day headings with the day's total ("Today · 47 min ·
  5 clips") and folds a day's brief clips (under a minute, closed cleanly, no copy; two or
  more) into one `FoldRow`, a disclosure button directly under the day's heading (and under
  its session rows), in the window and the menu-bar panel: chevron right and "Show 3 clips
  under a minute · 1 min", chevron down and "Hide …" when open; it stays in place, so it
  also folds them away; by length or size the list is flat. This app's own recording in progress shows the live preview. Click plays the share copy; under the pointer a
  share menu of the other speeds and the two full-size copies, each named by how long it
  plays, and a folder button; right-click offers all of them. Pictures and context stay in
  memory; nothing is written.
  The code lives in three targets (plus `OneHertzGuard`, see Conventions): `OneHertzUI` holds the views and the model,
  `OneHertzApp` is the entry point and the icon, and `OneHertzSnapshots` renders the views
  offscreen. `MenuView` reads `RecorderModel` and hands plain values to `MenuPanel`
  (`CaptureState`, `Clip`, `ClipDetails`, `MenuSettings`, `UpdateState`), so a tool can
  draw the whole window or any part in any state, clips under the pointer and Preferences
  included. The values that change every second of a recording (`LiveCapture`: elapsed,
  frames, size, the live preview) are the exception: `MenuView` passes closures (`live`,
  `livePicture`) that only `LiveCapturePane` and the recording's `ClipPicture` call.
  Observation redraws the view whose body read a value, so when `MenuView` read them, every
  second re-sorted the clips and rebuilt the day sections and `UsageStats` for the whole
  library. Keep per-second reads out of `MenuView` and `MenuPanel`;
  `thePanelLeavesTheLiveValuesToTheViewsThatShowThem` checks the panel. `details(for:)`
  only reads: a clip coming into view (`want`) is what keeps its picture in the cache. `RecorderModel` takes the library folder and a `UserDefaults` (a tool can draw
  the idle menu on a scratch library without touching the app's settings). `CopyMenu` in
  core describes the share menu as plain values. Both updaters map to one `UpdateStatus`.
  `MenuPanel` paints `windowBackgroundColor` itself: the menu-bar panel is clear glass on
  macOS 27 and ignores `containerBackground(for: .window)`
  (`research/2026-12-01/menu-panel-opacity`).
- Updates: a dev build's `AppUpdater` rebuilds its checkout. A public build's
  `ReleaseUpdater` runs Sparkle 2 (pinned exactly), only when Info.plist names a feed and
  key. Automatic checks stay off until the person agrees; a background find marks the
  menu-bar item instead of opening a window (gentle reminders); Install and Relaunch waits
  while a recording runs. `sparkleIsPinnedAndSignedInsideOutOnlyForPublicFeeds` checks the
  pin, the signing order and that only public builds get the feed.
- Icon: `AppIcon.icon` is an Icon Composer document (four groups, separate glass and shadow
  layers, per-appearance images), in the same family as another app icon by the maintainer:
  the bezel, tray shadow, dot grid and fills are that icon's files. Edit it in Icon
  Composer, or regenerate it with `research/2026-11-24/app-icon/build_onehertz_icon.py`
  into a new folder. That research folder names the other app, so it is not exported.
  `appIconIsACompleteIconComposerDocument` checks the rules Icon Composer enforces without
  saying why (at most four groups, never a base key beside its `-specializations`), that
  every image is present at 1024 px, and that no PNG carries text or EXIF metadata.

## Conventions

- Deployment target is macOS 27. The recorder uses macOS 27's `AVAssetWriter` input
  receivers (`PixelBufferReceiver`, `SampleBufferReceiver`), `AVAssetReader` output
  providers, `CVReadOnlyPixelBuffer`, and `CMReadySampleBuffer`.
- `AVAssetReader` / `AVAssetWriter` operations that can block their thread (including
  `AVAssetReaderOutput.Provider.next()`) run under
  `withTaskExecutorPreference(BlockingExecutor.shared)`, never straight on Swift's
  cooperative pool. Swift has one cooperative thread per core; a few blocked reads at once
  used them all and hung CI on the eight-core mini.
  `morePlaybackCopiesAtOnceThanCoresAllFinish` hangs if one slips back in.
- A copy (`ShareExporter`, `Retimer`) hands frames to its `AVAssetWriter` receiver through
  `Feed.append` (`appendImmediately`, asked again every 2 ms, at most 30 s without a frame
  taken), never the receiver's own `await append`: that call sometimes never returned and
  never threw, which left a copy waiting for good and hung about one CI run in ten
  (`research/2026-12-04/test-hang`). `copiesNeverWaitOnAWritersOwnAppend` fails when one
  slips back in.
- Swift cannot catch an Objective-C exception, and one nobody catches ends the app and
  the recording with it (it did, twice: `research/2026-12-04/quit-while-recording`). Calls
  known to raise run under `Guarded.run`, which throws the exception as a Swift error (one
  Objective-C function in the `OneHertzGuard` target does the catching): laying out text
  (`NSAttributedString`, `CTLine`) and making an `AVAssetWriterInput`.
  `callsKnownToRaiseObjectiveCExceptionsRunUnderGuarded` fails when one slips out.
- `Guarded` does not catch what Core Text raises from inside its own code: the app quit a
  third time with the raise under `Guarded.run` (`research/2026-12-09/menu-bar-font`). The
  cause was a nil font. `NSFont.monospacedSystemFont(ofSize:weight:)` returns nil now and
  then when nothing holds the font from the call before, Swift cannot see it (the call is
  declared nonnull), and Core Text raises on the nil in the attribute dictionary. Never
  call it from Swift: text drawn again and again takes its font from a `HeldFont`, made
  once through a nullable call and kept for the life of the process, and draws no text
  while that is nil. `noSwiftSourceAsksAppKitForTheMonospacedSystemFont` and
  `theItemKeepsOneFontForTheLifeOfTheApp` hold it. The other system-font calls
  (`systemFont`, `monospacedDigitSystemFont`) were never seen to return nil.
- Before making an `AVAssetWriterInput`, ask the writer `canApply(outputSettings:)`: an
  input made with settings it refuses raises an exception. The Mac's
  hardware encoder serves 32 sessions at once and refuses the settings past that, so
  `ShareExporter` runs two encodes at a time through a `Gate`, and the tests' master
  fixture takes turns the same way.
- CI runs only on the Mac mini: `runs-on: [self-hosted, mini]`, one job per workflow, a
  `timeout-minutes`, artifacts only on failure. Never name a hosted runner.
- CI tests use synthetic frames. They must not capture the screen and must not need
  `ffmpeg`, which is not on the mini's non-interactive path.
- An open SwiftUI menu cannot be drawn offscreen. Check a view change with
  `OneHertzSnapshots`: read `labels.txt` first, then the `look/` copies. Check an open menu
  by its text. CI builds the tool but does not run it.
- A check of the running window is driven by the agent with a screen-control tool, not
  handed to the maintainer as a list of clicks. Such a tool cannot see a menu-bar-only
  app, so launch the dev build with `open --env ONEHERTZ_SHOW_IN_DOCK=1 <app>` (an ordinary
  app for that launch; the setting is not written) and ask for access to the dev bundle
  id. Count players with `heap <pid>`; measure with `top`, `footprint` and `sample`. What
  such a tool cannot do in the background: send a ⌘-shortcut (those stay on
  `WorkspaceShortcutTests` unless the maintainer hands over the screen). With the whole
  screen the tool's ⌘-shortcuts reach the app, but its Escape key was seen not to: ask the
  maintainer to press Escape. After a relaunch
  the tool's window id is stale: release its hold and capture again. A hung build ignores
  `pkill` (SIGTERM is handled on the main queue): `kill -9` only a build the agent started
  that is not recording. A test recording lands in the real library: keep it short and
  say how many were made.
- Live capture and performance tests run locally on the MacBook. They need Screen
  Recording permission and the real display.
- `main` is protected by the required `test` check. Changes land through PRs.

## Research

`research/<date>/` holds dated measurement records and the throwaway sources that
produced them. They are evidence, not product code: add a new dated folder instead of
editing an old one.

A signal meant to tell two sources apart (a person's input from software's) is sampled
during the maintainer's ordinary use, with both sources present, before code rests on it.
Posted scrolls were built into the recorder as a sign of an agent from runs made while
nobody was at the Mac; a 45-second sample of ordinary use then showed a mouse helper
posting every scroll of the wheel (`research/2026-12-10/agent-input`).

A fix for a fault that comes and goes is run under the program that reproduces the fault:
the old code failing and the new code passing in the same minutes. When the fault cannot
be reproduced, the record says the fix was not seen to work. The 2026-12-04 guard was
tested only against a made-up exception, and the app quit again five days later
(`research/2026-12-09/menu-bar-font`).
