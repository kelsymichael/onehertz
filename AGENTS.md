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
- What a person notes about a recording, and the project list, are numbered files
  (`notes.json`, `notes-2.json`; `projects.json`, `projects-2.json`): every change is a
  new file holding the whole state, and the highest number that reads wins. Nothing
  tidies the earlier ones away.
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
  Stop Capture in the window's header and the menu-bar panel; no shortcut) moves between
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
  same `makeSession`. Under the summary is a preview of one clip: the first in play order
  until a click on a row or a strip segment picks another (`SeveralClipsInspector.previewed`;
  the pick is the inspector's own state and falls back to the first when that clip leaves
  the selection), with "Clip 2 of 3 · headline" under it, the row's picture ringed and the
  segment at full strength. It is the same `InspectorPlayer`, so it plays that clip's share
  copy at the speed in use, one movie at a time; with no copy it is a picture and makes
  none. It does not play on into the next clip. Seen in the running app: the first clip
  shown, a row click and a segment click changing it, Play, no player left after the
  change, a drag still reordering. Under the preview is `SequenceStrip`: a segment per usable
  clip in play order, as wide as its share of the video's playing time
  (`SeveralClips.sequence`, time away left out; `SeveralClips.widths` keeps a sliver 4 pt
  wide) in its lead app's `AppTint`, numbered where there is room. The list is
  `SequenceRow`s: the clip's picture with its number in the segment's colour, the headline,
  when, and the length. The pointer on a segment marks its row and the reverse, through a
  `HoverLink` of the inspector's own that only the segments and the rows' marks read. A
  row asks for its picture when it appears (`actions.appear`) and never takes the ask
  back: the clip's card may be waiting on the same read. The play order is the order
  recorded until the person drags a row to another place (`SeveralClipsInspector.Drag`;
  rows of a fixed pitch, so `target` and `shift` place them without measuring; a grip on
  each row and "Drag to reorder" by the heading, then "Reset Order"; the pointer over a
  row is an open hand, closed during a drag (`pointerStyle`; none on a made video's rows);
  VoiceOver has Move Up and Move Down). A row held at the list's edge does not scroll it. The order is `WorkspaceSelection.order`: session state that a
  ⌘-click keeps and a plain click, a ⇧-click or a cleared selection lets go of.
  `SeveralClips(_:order:)` arranges `usable` by it (`isCustomOrder`, "In your order"),
  and the strip, the bar's button, `SessionMatch.existing` and the sidecar all follow
  `usable`. `makeSession` makes the video in the order it is given and sorts nothing: a
  day's button hands it oldest first. A made video's list has no grips and nothing to
  drag, and its inspector's header carries the row's film mark: the file exists. A selected recording that is in progress, or has no
  length to read, stays selected and is left out ("3 clips · 2 can be exported"), and
  under two usable clips the button is off. It works across days and in a list sorted by
  length or size. A session file gets a sidecar, the same name with `.json` (`SessionRecord`: version, the
  source recordings' folder names in play order, speed, height, made, video seconds,
  recorded seconds; no paths, titles or app names; created new, never overwritten),
  written by `RecorderModel.makeSession` and `hz session` after the export. It stays on
  this Mac and no share copy refers to it. `RecordingLibrary.sessions(in:)` lists the
  files in `Sessions/` (one with no sidecar from its name; unfinished or unreadable ones
  skipped), read by `refresh()` into `RecorderModel.sessions`, never in a view body. In the
  grid with a date sort, the videos made of a day are a menu on the day's heading beside
  the One Video button (`VideosMenu` in `DayHeadingTools`: "5 videos", newest first, each
  item plays its file with `openSession`, then "Show in Made Videos"; the heading steps
  the menu and then the button down to icons); none in a flat sort, the list or the
  menu-bar panel, and with a filter on only if one of its clips is listed under that day.
  The days hold no `SessionRow`: those are in "Made Videos" (they once stacked between a
  day's track and its clips). A click on a session row selects it in place of any
  clip (`WorkspacePanel.selectedSession`, the row's id; a clip click or Escape lets go) and
  the inspector becomes `SessionInspector`: "10 clips · 60×", when it was made, a Recorded
  tile (the clips' recorded time) beside a Plays tile ("1 min 4 sec at 60×"), the height
  and size, Play and Show in Finder, and the clips in play order from the sidecar and the
  clips already listed (one not listed by the moment its folder name gives); a file with
  no sidecar says so. Its list is the same `SequenceRow`s (a blank picture for a clip not
  listed), with the `SequenceStrip` above only when every clip is still listed
  (`SessionInspector.sequence`). A `SessionRow` carries `SessionFilm` before its buttons:
  the pictures of the video's listed clips in play order, joined as one dark strip, then
  "+4" for the rest; 6, 4, 2 or 1 pictures as the row has room beside its words (`filmSteps`), none when
  there is no room or no clip is listed. A file with no sidecar shows the one clip its name gives. It opens no file, makes no player, and there is no selection bar for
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
  which lays out the header, the library panel, the centre and the inspector
  (`ClipInspector`, with `InspectorPlayer`). The header is the toolbar (`WorkspaceToolbar`:
  the sidebar toggle, the title, Show in Finder and the inspector toggle) and the capture
  controls (`WorkspaceStrip`), which are in every window whatever is hidden: Record / Stop
  Capture, Pause, the display's name, the state, the recording's clock, today's total and
  "Stats & Display". The header is about the window and the capture; what acts on the
  clips is in `ClipsHeader`, directly over them (see "The clips header" below). From
  `WorkspaceMetrics.oneRowHeaderWidth` (900; it was 1160 while the filter field, the sort
  and the layout switch were in that row) they sit in the
  toolbar's row (`isInline`); under it they are a row of their own below it. The width is
  fixed, not "when it fits", because the row grows when a recording starts and the header
  must not jump then (`theCaptureControlsFitTheToolbarFromTheOneRowWidth` holds it to the
  widest state). The strip reads no per-second value: the clock is the leaf `LiveClock`
  (nothing read while the window is hidden) and the live preview is `LivePreviewCard` at
  the head of the "Stats & Display" popover, made only while the popover is open, above
  the display picker and the overview (the one place the window shows the overview and
  its "Apps in front" filter rows). The button is quiet-filled (an "on" fill while open)
  and the popover is anchored to it; `showsDetails` lives in the panel, so a header that
  moves between one row and two keeps it. A press of the button goes by `DetailsToggle`,
  not by turning `showsDetails` round: macOS closes a popover as the mouse goes down
  anywhere outside it, its own button included, and the button acts as the mouse comes
  up, so a plain turn-round found the popover closed and opened it again, and a click on
  the button could not close it (seen in the running app with a real click, 2026-12-15; a
  screen-control tool's background press has no mouse going down and closed it, which is
  why it went unseen). The popover's binding tells `DetailsToggle` when the popover goes
  away by itself, and the one press within half a second of that opens nothing
  (`aClickOnStatsAndDisplayClosesItsPopoverAndLeavesItClosed`). A press held longer
  still opens it again. Seen in the running app with real clicks (the whole screen
  handed over, the window in front, the light appearance): a click opening the popover,
  a second closing it and it still closed two seconds on, a third opening it; a click
  elsewhere in the window sending it away and a later click on the button opening it;
  and a background press still opening and closing it. Not seen: a press held past
  half a second, Escape, the button as its icon alone. What the popover holds is
  `CaptureDetails`: 300 pt
  wide, as tall as its content up to 780 pt and scrolling past that (its tallest state, a
  recording with six apps, is 757 pt; at a fixed 560 the last app row was cut off). The
  popover keeps the height it opened at (seen, the cause not found): opened with the apps
  still being read it was 469 pt tall and cut them off after the first when they arrived,
  in a scroll view and just the same with the content laid out plainly under a
  `ViewThatFits` (both in the running app). So the apps arriving must not make it taller: while they are read
  their section holds a full list's room (`OverviewStrip.appCount` rows, not drawn,
  under the words), and a shorter list leaves room to spare
  (`thePopoverIsAsTallWhileTheAppsAreReadAsWithAFullList`, which measures the content and
  not a popover). Seen in the running app: the first open after a launch 644 pt tall with
  all six apps. Two things can still outgrow an open popover and are left to its
  scrolling: a list of under six apps that gains one when the totals are read again, and
  a recording started while it is open, which adds the preview. It lies on a
  solid ground of its own (`Palette.popover`, as the popover's
  `presentationBackground` and behind the content): a step off everything it opens over,
  darker than a day's surface and the canvas in light and lighter than them in dark, in
  the header's tone (`Palette.chrome`'s values), with the three tiles white on it in
  light (`thePopoversGroundStandsOffWhatItOpensOver`). On the inspector's fill it was one
  level from a day's surface in light (248 against 247) and 4 darker than one in dark (36
  against 40), and in light its tiles were 6 levels off it: the maintainer found it got
  lost, most of all in light. The rim and the shadow round a popover are the system's. A
  capture of the window's content alone leaves both out (a screen-control tool's
  pictures, `screencapture -o -l`); a capture of the screen region (`screencapture -R`),
  or of the window with its shadow (`-l` without `-o`), shows them. A hairline of the app's own
  inside them doubled the rim and crossed the arrow's base, and the system hands the
  content no shape to stroke (`ContainerRelativeShape` is a plain rectangle there): both
  tried in the running app, 2026-12-15, and left out. It is content, not chrome: on the
  system's popover material a clip's picture behind it coloured the figures. The three
  figures are tiles; the charts and the apps lie on the ground with a hairline between
  sections (`OverviewDetails`' `.sidebar` style); small text is the secondary colour;
  an app row (`OverviewAppRow`) lights under the pointer and the heading beside it says
  "Click to filter". The `stats-popover`, `-reading` and `-recording` scenes draw it. Seen
  in the running app, light and dark, in a window not in front: the solid ground with the
  arrow in its colour, the tiles, the charts, six apps. Seen in the light appearance: a
  click on an app's row marking it, adding its chip under the clips header and turning
  the Filter face blue, and a second click taking all three back. Seen on the new
  ground, over the grid, in a window not in front (window captures, so without the
  system's rim and shadow): in light the ground 241 against a day's surface at 247 and
  tiles at 255, in dark 48 against 40 and tiles at 58; and over the list in light with
  the window in front, the ground 241 on rows at 255. In captures of the screen region
  (a trial build with these colours, in front and not) the system's rim and shadow are
  there in both appearances. Not seen: the row
  lighting under the pointer, the popover during a recording. The left panel is the library
  (`WorkspaceSidebar`): "All Clips", "Favorites" and "Made Videos" with their counts (`LibraryScope.fixed`),
  then a "Projects" section, one row per project (`LibraryScope.project(id)`; the scope is
  kept for the session only), then at the foot `LibraryFootprint` (the masters' and the
  made videos' sizes, which the listing already has; copies inside a recording's folder
  are not sized and the help says so), the update status, Preferences (in place of the
  panel's body) and Quit. The "Library" and "Projects" headings are buttons with a chevron
  that put the rows under them away or bring them back (`MenuSettings.collapsesLibrary`,
  `collapsesProjects`; user defaults `workspaceCollapsesLibrary`,
  `workspaceCollapsesProjects`; both open at first). A section put away keeps its heading
  (Projects its +) and lists no row, the chosen one included; the + opens Projects before
  its sheet. A section's rows are one group that comes and goes by `DrawerReveal` (0.16 s,
  nothing with Reduce Motion): the rows stay where they are and are uncovered from the top
  as the heading below moves away, covered again as it comes back; a fade showed them
  through that heading (seen in 60 fps captures of the running app, both ways). The `workspace-sidebar-closed` and `-projects-closed` scenes draw it. It shows nothing about the capture. "Made Videos" puts
  `MadeVideosPane` in the centre in place of the clips (`WorkspaceClipsPane`): every
  session file, newest first, as `SessionRow`s, a click selecting one for
  `SessionInspector`; the notice stays at its head. It has no clips header, so no filter
  field, sort or layout switch: none of them acts on a made video. With no field or chip
  row to show a filter or clear it, none is in force there: the derive runs without the
  text and the chips while the scope is Made Videos, so a video's row and its inspector
  find every clip, and the filter is back, with its field, when the clips are
  (`noFilterIsInForceOverTheMadeVideos`); Escape there goes to the selection, not to a
  field or chips nothing shows (`EscapeAction.choose(filterShows:)`). ⌘F there goes back to
  "All Clips" and puts the cursor in the field (50 ms later, once the field is drawn), and
  so does adding a chip from the popover's app rows (in Favorites or a project a filter searches within). With the inspector hidden a
  `SelectionBar` under the clips takes the selected clip's speed, Export, Inspect and
  icons. The window opens at 1240 x 820 and its frame is autosaved as
  `OneHertzWorkspace`. Its smallest size is 440 x 560 whatever is shown, and the panels
  answer the width. The two kept settings are what the person wants; what is drawn is
  `WorkspaceLayout.fitted(to:)` that width, so the centre column is never under
  `WorkspaceMetrics.centreMinimumWidth` (440, one card of 200 plus margins): with the
  sidebar (240) and inspector (300) both wanted, the inspector gives way under 980 (the
  selection bar stands in) and the sidebar under 680; wanted alone, the
  inspector holds to 740. Widening brings back what was wanted, a resize writes no setting,
  and a panel the person closed stays closed at any width. A toggle goes by what is drawn:
  opening a panel the window has no room for grows the window to fit it, as a Finder window
  does (`WindowReach.widen`; the left edge stays unless the screen ends, never wider than
  the screen, nothing in full screen). The panel keeps the width only as the last breakpoint
  passed (`WorkspaceLayout.step`), so a drag redraws it when a column comes or goes, not at
  every point. A column that comes or goes slides at its full width past the window's edge
  (`.move` on the sidebar and the inspector) while the centre takes the room and the selection
  bar slides off the bottom, all on `Motion.column` (an ease-out with
  no ease-in, 0.42 s; `research/2026-12-10/panel-motion`), set by one `.animation` on the
  columns for a change of `shown`. Each sliding part is a `geometryGroup` (`movesAsOnePiece`),
  so its insides are placed once and only the whole moves: without it a button's words
  stood apart from the button on the way in, and a `transaction` that took the animation
  from the insides took it from the slide too. Nothing animates with Reduce Motion on or while the
  person drags the window's edge (`WindowReach.isResizing`). `WorkspaceTypesTests` holds the fitting; the `workspace-fit-bar` and
  `-fit-strip` scenes draw every column wanted one point under each breakpoint, and the
  `workspace-header-*` scenes the header in one row, in two and at 440, at rest, recording
  and paused. Both bars
  (`SelectionBar`, `SeveralClipsBar`) draw `.raisedBar()`: a rounded panel of glass 8 pt
  in from the column's sides and foot, inside the height the panel gives the bar
  (`WorkspaceMetrics.selectionBarHeight`, 60), with a shadow under it and filled and
  outlined icon buttons. The
  bar floats: it is the centre column's bottom `safeAreaInset`, so the clips scroll on
  under it and their last row stops above it.
  Chrome (`Chrome.swift`) comes in two kinds; content (the clips, a day's surface, the
  inspector) is solid. The frame is `ChromeFrame`: one `NSVisualEffectView` (the system's
  sidebar material, behind the window, following the window's active state) drawn once
  behind the whole `WorkspacePanel`. It shows as the header (the toolbar and the capture
  row with no line between them, one line under both) and the sidebar (to the window's
  left and bottom edges, one line on its trailing side, as sidebars are again on macOS 27),
  because the centre column and the inspector cover the rest with their own fills. It
  never moves: a column that slides only covers or uncovers it. What floats is
  `chrome(in:)`: system glass, only on the two selection bars, where the clips pass under
  it, with `LiftShadow` behind (a shadow kept outside the bar's shape by an inverse mask,
  and to the sides no further than the column's edge, so it never lies on the sidebar or
  the inspector). Nothing else is glass, and `glassIsOnlyOnTheSelectionBars` holds that:
  in 0.11.0 the header and the sidebar were each one glass surface, which with nothing
  passing under it is a grey fill, and the Record button inside the header's glass was
  drawn washed out, as if it were off (seen in the running app in a window that was not
  in front, light and dark, 2026-12-15; solid on the frame in the same state). Neither
  glass nor the material draws offscreen
  (under `cacheDisplay` glass is bare text), so the snapshot tool sets the `flatChrome`
  environment value and the pictures show `Palette.chrome` and a hairline instead: a
  snapshot shows where chrome is, never how it looks. A snapshot also draws a shadow's
  vertical offset upside down (measured on the layout switch's mark, main and this
  change alike): judge which way a shadow falls in the running app. With the window in
  front the frame takes colour from behind the window, so words on it keep to the text
  colours: the accent colour on the header's Finder and "Stats & Display" labels measured
  1.7:1 in the dark appearance with something light behind the window, and both now take
  the control's own colour (7.1:1 and 5.6:1 measured with something dark behind; about
  4.2:1 worked out, not measured, for the light case). Seen in the running app, light
  and dark, with the window in front and not: the header and the sidebar as one surface,
  the Record button solid, the sidebar's line, a selection bar's glass with the clips
  passing under it and its shadow ending at the column's edge, the capsules. Seen in one
  appearance: the list layout under the bar, Made Videos, the "Stats & Display" popover,
  Preferences, the sidebar hidden. Not seen: a column in the middle of its slide over the
  frame, Reduce Transparency, the two labels with something light behind the window
  after the change.
  Not chrome: the inspector (`Palette.inspector`), day surfaces, clip cards,
  `capsuleControl` (it lies on a day's surface) and the menu-bar panel. New floating
  chrome uses `chrome(in:)`; it calls no `glassEffect` of its own.
  The clips header (`ClipsHeader`, 44 pt, the first row of `WorkspaceClipsPane`): what is
  listed ("CLIPS", a project's name or "FAVORITES", then the count and size) and, beside
  it, everything that acts on the list, in the order a person narrows and then arranges:
  the filter field (⌘F; the binding is still the toolbar's hidden button, so it works
  whatever the centre shows), the "Filter" menu of chips, the sort, the "View" menu (grid
  only) and the grid or list switch. The field, the sort and the switch were in the
  window's toolbar until 2026-12-15, a row and a panel's width from the clips they change.
  The header steps down by the centre column's width (`ClipsHeader.Fit`, read from a
  `GeometryReader`): from `WorkspaceMetrics.clipsHeaderWordsWidth` (690) Filter, the sort
  and View carry their words, under it they are icons with the same help; from
  `clipsHeaderCountWidth` (550) the count and size show; the title, the field (192 pt
  down to 120) and every control stay at 440. The default window's centre column is 700,
  so it shows every word. Fixed widths and not a `ViewThatFits`: the
  count changes as a person types ("63 clips" to "2 clips"), and an arrangement chosen by
  what fits would put another field under the cursor.
  `theClipsHeaderFitsTheWidthEachStepStartsAt` holds each step to its width under the
  longer built-in title, "FAVORITES", with a count in the hundreds (measured under
  "CLIPS": 652, 507 and 379 pt; "FAVORITES" is 33 more), so a built-in title is never
  cut; a project's longer name is, with an ellipsis.
  `theFilterTheSortAndTheLayoutAreInTheClipsHeader` holds that the toolbar lists none of
  them; the `workspace-clips-header-words`, `-icons` and `-no-count` scenes draw the
  steps, and `labels.txt` follows them (`ClipsHeader.labels(width:)`: no count where none
  shows, "[an icon]" on a menu drawn as one). Seen in the running app, in a window not in
  front: the header over the grid (with View) in the light and dark appearance, over the
  list (no View), and at 522 pt with both side panels open (icons, no count); words typed
  in the field narrowing the list while the field kept its place and its text, and Clear
  Filter; Made Videos with no clips header. Not seen there: ⌘F, ⌘F from Made Videos,
  Escape, a project's long name cut.
  Nothing
  squeezes: the selection bar, the toolbar
  and the strip each step down through ordered arrangements in a `ViewThatFits`, widest
  first. The bar (`SelectionBar.Arrangement.ordered`) drops the metadata line, then turns
  the speed control into a menu, then Inspect and Export / Open into icons, and cuts only
  its title column with an ellipsis; its speed control takes its own width (a fixed one let
  its segments run under the next button). The toolbar's Finder loses its word, then the
  title goes. The capture row cuts the display name,
  then "Stats & Display" becomes its icon, then today's total goes, then the display's
  name; Record, Pause, the state and the clock stay. `WorkspaceResponsiveTests` holds the order and
  that the narrowest step of each fits the smallest centre column; the `workspace-w440` to
  `-w760`, `workspace-bar-min`, `-bar-900` and `-all-min` snapshot scenes draw them. In
  the window a click selects a clip (⌘-click and ⇧-click select several, see Sessions) and a
  double-click plays its share copy; Escape clears the filter's text, then the chips, then the selection. There is
  one share speed for every clip (`MenuSettings.playSpeed`, set from the bar or the inspector's segments).
  The inspector plays the share copy of that speed inline and makes one first when there is
  none; it never plays the 1 fps master. For this app's own recording in progress it draws
  the live preview instead, through `Clip.livePicture` read by `ClipPicture` inside
  `InspectorPlayer`'s still picture (no player, no play button, no read in the panel;
  `theInspectorOfTheRecordingInProgressDrawsTheLivePictureInItsLeaf`). A clip's search text holds its `usedApps`
  (`ClipDetails.apps`, read with its context line, in memory), so a filter by an app's name
  finds every clip that used it, not only the ones it led. Each row of the overview's "Apps
  in front" (the "Stats & Display" popover; not the menu-bar panel, which has no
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
  one is on (an × per chip, "Clear All" from two, scrolling sideways), and the "Filter" menu
  beside the header's field offers them all (its face is the accent colour while any is on). Chips are kept for the session only, are part of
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
  not. Shortcuts: ⌘B sidebar and ⇧⌘B inspector (the toolbar toggles), ⌘F filter (bound in the toolbar; the field is in the clips header),
  and ⌘R Record, ⌘, Preferences, Escape and ⌘Q (`WorkspacePanel`'s hidden buttons, so they
  work whatever is hidden), and ⌘1 to ⌘9 for the library's places (`LibraryScope.places`:
  All Clips, Favorites, Made Videos, then the first six projects in list order, so a
  project's number moves with the list; `WorkspaceKeys.Key.place`). A number goes there
  with the sidebar hidden or a section put away, leaves open Preferences open (the centre
  changes beside them; `aNumberKeyNeverClosesPreferences`), and does nothing with
  no such row or under the project sheet; a row's help names its key. Seen in the running
  app: both headings closed and opened, the + opening Projects, ⌘1, ⌘2, ⌘3, ⌘5 (a
  project), ⌘9 with no row, ⌘3 with Preferences open (they stayed open and the centre showed Made
  Videos), and a relaunch that came up with Projects put away. Each is bound once; `WorkspaceShortcutTests` checks it in the
  scenes and in the source. A shortcut's action only names its key to `WorkspaceKeys`
  (`keys.press(.sidebar)`), and every pass of `WorkspacePanel.body` sets what the keys do:
  a `keyboardShortcut` was seen to run a button's action from an earlier pass, with that
  pass's values, once text had been typed in the filter
  (`research/2026-12-09/stale-shortcuts`). Escape is not a button: `EscapeKey` reads it
  where key presses enter the app, for its own window only.
  The list layout is a table (`WorkspaceClipTable`, hand-built so it draws offscreen and
  keeps the window's own clicks): a header row that stays put, then one 38 pt row for
  every clip the filter leaves, short ones too, with no days, no fold and no made videos
  (so in the list every clip can be selected: `listsEveryClip` in the derive key, one
  filter pass for a change of layout).
  Columns are Title (picture, headline, the orange tag), Date, Length, Size and Copies; a
  click on Date, Length or Size sorts by it and a second click turns it round (`ClipSort`
  has `shortest` and `smallest` for that), the sorted heading carrying a chevron. Columns
  go by the centre column's width (`ClipTable.Fit`): Copies from 660, Size from 560, and
  under 480 the Date is the day alone; Title and Length always stay.
  When a side panel comes or goes the table's cells glide with its edges on the column's
  animation: the table is a `geometryGroup`, so they are placed inside it and not each
  from its own place in the window. A column that comes or goes with the width slides at
  the trailing edge (`ClipTable.columnTransition`; a fade left it standing where the
  others were moving to, text over text), and a row's title is cut for its new width at
  once and its cell's edge uncovers or covers it (`transaction` then `clipped`: a text
  whose width animated drew its ellipsis apart from its words). Seen in the running app
  (60 fps window captures): the sidebar and the inspector each opened and closed over the
  list, the "Filter" button moving with the columns.
  `WorkspaceClipTableTests` holds it; the `workspace-list` and `workspace-table-*` scenes
  draw it.
  Notes (`ClipNotes` in core: a title, favorite, one project id; a favorite is stored under the key `keeper`, its first name, so earlier notes files still read; `ProjectList`: id, name,
  one of seven colours; both through `NumberedJSON`, see "Never delete"): the library
  listing reads each recording's newest notes into `Recording.notes`, so a change is in
  the derive key by itself, and `refresh()` reads the project list into
  `RecorderModel.projects`. They stay on this Mac; no share copy or session sidecar names
  them. The model writes (`setTitle`, `setFavorite`, `setProject`, `newProject`,
  `renameProject`, `recolourProject`, `removeProject`; a change that changes nothing
  writes nothing; a failure is `notesFailure`, one warning line under the title field)
  and lists again; these small writes run on the main actor. A title replaces
  `Clip.headline` everywhere, the menu-bar panel included (`automaticHeadline` is the
  line without it, and search matches both). A clip with any note is never folded as
  short. The inspector has a "Title" field (`ClipTitleField`: the draft is its own
  state, saved on Return, on losing focus and when the field goes, so to the clip it was
  typed for; empty is the automatic line; no pass while typing), a favorite button and a
  Project menu; the right-click menu has the favorite item and a Project submenu; several
  selected clips get one favorite button and one Project menu ("Mixed"). A favorite has a
  star on its card and before its table title; a project is a dot and name on the card's
  line and in the table's Copies cell. Favorites and a project are scopes narrowed in the
  filter pass (`WorkspaceSearch.filter(favoritesOnly:projectID:)`; the scope is in the
  derive key and not in `Base`: one pass, no new base); a scope whose project is gone is
  All Clips (`LibraryScope.resolved`). Projects reach the menus through the
  `projectContext` environment value set in `WorkspacePanel`, which owns `ProjectSheet`
  (new and edit: a name and a colour) and the confirmation before a project is removed
  (its clips keep their notes and show no project). Escape goes to the sheet or the
  confirmation, then the title field (the stored title back, focus dropped), then
  Preferences, the filter, the chips, the selection. `ClipNotesTests`, `ProjectListTests`,
  `NotesModelTests`, `FavoritesAndTitlesTests` and `ProjectsTests` hold it; the
  `workspace-favorites*`, `workspace-project*` and `project-sheet*` scenes draw it. Seen in
  the running app: a new project from the sheet, a title saved by Return and emptied
  again, a favorite marked and unmarked. Not seen there: the menus, Rename, Remove, Escape.
  Days in the window (`DayTimeline.swift`; the grid only: not the list, not the menu-bar
  panel, not a flat sort): every day is open, and a day is one surface, open or closed
  (`daySurface`: `Palette.strip`, radius 12, one `Palette.edge` line), with its heading
  and chevron at the head in both states. An open day's heading, track, cards, short
  clips' line and foot stay separate rows of the lazy stack, so cards are still made as
  they scroll in, and each row draws its part of the surface (`DaySurface.Part`); a flat
  sort has no surface and its cards lie on the canvas. The clips header's "View" menu (grid only)
  has three kept options (`MenuSettings`, user defaults `workspaceFoldsShortClips`,
  `workspaceCollapsesEarlierDays`, `workspaceShowsTimeline`): "Fold Clips Under a Minute"
  (on), "Collapse Earlier Days" (off; on, every day but the first is one row) and
  "Timeline" (on; the track under open days). In a list sorted by length or size there
  are no days: the menu says so, disables the three and offers "Sort by Newest First". A search or a filter opens every day, and a
  day the person opened or closed stays so for the session (`DayRows.isOpen`, `dayChoices`
  in `WorkspacePanel`, the chevron beside a day's heading) until the collapse option is
  toggled, which lets go of those choices. A day's short clips come after its cards
  behind `ShortClipsLine`, a quiet line ("3 clips under a minute · 1 min · Show", then
  "Hide" with the clips back in time order); with the fold option off there is no line
  and no folding, and since folding is decided in the derive, `foldsShort` is part of
  the derive key (one pass for a change; the other two options run none). An open day has
  `DayTimelineBand` under its heading, with no box of its own: "When it happened", a track from 6 AM to 10 PM that
  grows to the hour for a clip outside it, one block per clip from its start for its
  recorded length (`DayTimeline.make`: start and length only, so a pause or a sleep ends a
  block before the clock did; cut at midnight; at least 4 pt wide), a red line at the
  present moment today. A block's colour is its lead app's (`AppTint`, a fixed hash of the
  name, grey until the context is read; red while recording). A click on a block selects
  its clip (a folded clip's day is unfolded first, `WorkspaceClipsPane.pick`: a clip is
  selected only where it is listed; VoiceOver's press does the same); the pointer on a block rings its card and on a card marks its block through
  `HoverLink`, which only `TrackBlock` and `LinkRing` read, so a hover redraws those
  leaves and never the pane. A closed day is `DayRow` on the day's surface under its heading:
  pictures of its three longest clips (`DaySummary`; start time and length on each; a
  click selects, a double-click plays), "+2" for the rest (opens the day), up to two apps
  with the recorded time of the clips each led (names only) and the same track 8 pt high.
  It steps down in a `ViewThatFits`: fewer pictures, then no track. Both ask for the day's
  context (`wantContext`, never a picture) when they come into view. None of it is in the
  derive key. `DayTimelineTests` and `DayViewOptionsTests` hold the rules; the `workspace-days-open`,
  `-days-w440`, `-days-collapsed`, `-short-shown` and `-no-timeline` scenes draw them.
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
  only when the overview comes into view (`wantOverview`), not at launch. The header's
  clock reads nothing while the window is hidden. Two costs remain: an export progress
  report still re-derives the list, and `refresh()` still reads the library on the main
  actor. `WorkspaceLiveTests` evaluates every value the panel builds in the four
  layouts and expects no per-second read. Panes set type with `paneFont` and
  `paneMonoFont` (`PaneFont.swift`): the file guard's ban on `system(` also catches
  SwiftUI's sized system font.
  Controls come from one family (`Controls.swift`), in the window and the menu-bar panel:
  radius 8 (cards 12, chips a capsule), two heights (`ControlHeight`: 28 pt, and 34 pt for
  a pane's main action), one hairline (`Palette.controlEdge`). A button is
  `.buttonStyle(.control(kind))` on `ControlSurface`: `prominent` (accent: Export, Play,
  OK), `standard` (outlined: Favorite, the bar's icons, the display and project menus),
  `quiet` (the well: Inspect, Pause, "Stats & Display", `FoldRow`), `bare` (toolbar and
  header icons, a fill only when on) and Record / Stop / Resume (`RecordButtonStyle`, one
  style at both heights; Record's fill is `Palette.recordFill`, a fixed near-black in the
  light appearance and near-white in the dark, not `Color.primary`: in the menu-bar panel
  the label colour used as a fill drew pale grey, 195 of 255 against 35 in the window, and
  the button looked switched off there. That panel is the system's glass and does not
  draw a system colour as it is: darker in the light appearance and lighter in the dark
  one (a guess from screen captures), which is right on the panel's own ground and wrong
  on a surface of the other tone. With `.red`, Record's dot was a dark red (157, 0, 0) on
  the near-black button in light and a pale pink (254, 212, 214) on the near-white one in
  dark, and the preview card's green dot a dark green on its pill in light. So that dot,
  the card's state dot and the panel's "Live" dots on a clip's picture (not the window's,
  which the window draws as they are) are fixed colours too
  (`Palette.recordRed`, `readyGreen`, `waitingOrange`, the system's values for a dark
  appearance as AppKit gives them on macOS 27.2, which are not the ones from before
  macOS 26; `theDotsOnTheRecordButtonAndTheDarkPillsAreFixedColours`): a colour with
  values of its own is drawn as it is. Seen in the panel, light and dark, with the whole
  screen handed over: the fixed fill flat (33 and 229) with its words readable, the
  header's Finder icon grey, and with the fixed colours Record's dot one clear red in
  both appearances (235, 81, 77 as captured) and the card's "Ready" dot one clear green
  in both. Not seen there: the card's orange and red dots and the "Live" dots, which
  need a recording, and Stop Capture's and Resume's fills, which are still the system's
  red and orange: they lie on the panel's own ground, where the header's system green
  was clear, but nobody has looked). A choice of a few is `SegmentedControl`, the grid/list switch's
  look (`LayoutSwitch` is one; `SpeedSegments` is the share speed in the bar and both
  inspectors, a tick on each speed a copy exists at; Appearance in Preferences). Its mark
  is one shape behind the segments, placed by the chosen segment's bounds (an anchor
  preference), so a new choice slides it there on `Motion.segment` (0.3 s; nothing with
  Reduce Motion). Seen in the running app on the layout switch (60 fps window captures). A menu
  takes no button style of the app's, so its label is a `MenuFace` (the same surface, then
  `MenuChevron`, the one menu chevron) and the menu is made plain with `controlMenu()`. A
  heading or line that opens and closes leads with `DisclosureChevron` (right, turning
  down). The One Video button and the videos menu share `capsuleControl` (the family's
  fill and hairline in a capsule). The one
  exception is a card's share and folder `Chip`: it lies on the picture, so it is 24 pt
  with a solid fill (`Palette.controlOnPicture`). A new control uses these; it does not
  draw its own rounded rectangle.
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
  shortened to "128 · 12.34 GB" (`ClipsPane.shortened`). Finder there is the secondary colour:
  in that header blue says a setting is off its usual value (the sort, the speed, the
  overview open), and Finder is no setting. The preview card and the footers state no speed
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
  a drawing of the display, never a live capture. The frame is an overlay on the card's
  fixed 112 pt frame and sets no size: laid out in the card's stack, a 16:10 frame in a
  card over 179 pt wide made the stack taller than the card, and the clock's pill was cut
  off at the top (in half in the 300 pt popover's `stats-popover-recording` scene). The gear (⌘,) swaps the left pane for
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
  (`Clip.headline`); its picture's badge is how long the recording ran
  (`recordedLength`) and, in the window's grid, an arrow and how long the share copy of the speed in use plays
  ("32 min → 32 s", `Clip.playLength(at:)`, time away left out, whether or not the copy exists); the line under it is the time and what it is doing (`Clip.detail`),
  then `Clip.tags` drawn by `ClipTags`: an orange "not closed" or "cut short", and a blue
  tag for each copy that exists (`Clip.made`, also ticked in the share menu; a narrow card
  shows "3 copies"). The picture's badges are overlays on a fixed frame: laid out with the
  filling picture they were pushed past its edges and cut off. Size and the copy's length are in the help. `ClipSort` (newest,
  oldest, longest, largest, shortest, smallest; kept in user defaults, a recording in progress always first)
  orders the list in `MenuPanel`, from the sort menu in the clips header. By date,
  `ClipSection` puts the clips under day headings with the day's total ("Today · 47 min ·
  5 clips") and folds a day's brief clips (under a minute, closed cleanly, no copy; two or
  more) into one `FoldRow`, a disclosure button directly under the day's heading (and under
  its session rows), in the menu-bar panel only (the window has `ShortClipsLine`, see Days in the window): chevron right and "Show 3 clips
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
- First run: `OnboardingView` in a window of its own (680 x 600, fixed, only a close
  button; `AppDelegate.showWelcome`) opens at launch in place of the workspace when
  `Onboarding.isNeeded`: not finished before, and not someone already recording (macOS
  allows the screen and the library holds a clip). `ONEHERTZ_ONBOARDING=1` shows it for
  that launch whatever was done, and "Show Welcome…" in Preferences opens it again.
  Three pages (`OnboardingStep`), from plain values in `OnboardingPanel`: what the app
  is (`SecondsStrip`, a row of frames gaining one a second; still with Reduce Motion; then
  three `PointCard`s: the point's symbol on a tile of the card's colour, its fact in a tag
  ("1 Hz", "60×", "0 uploads"); a card never moves, and under the pointer its edge takes
  the colour and its shadow deepens, eased, which is its own state),
  the two permissions and why, then Appearance (three drawn `AppearanceTile`s), Show in
  menu bar, Show in Dock and Open at Login, all the same settings as Preferences and
  applied as they are pressed. Screen Recording is `ScreenAccess.resolve`: what macOS
  said at launch, what it says now and whether it has been asked (`askedScreenAccess`
  in user defaults; macOS shows its dialog once, so the button then opens System
  Settings). A grant made while the app runs is `.reopen`, with "Quit & Reopen"
  (`RecorderModel.reopen`, an app bundle only): macOS applies it to a fresh launch, and
  the page is kept (`onboardingStep`) so the reopened app comes back to it.
  Notifications are `NotificationAccess` from `RecordingAlerts.access()`. The window
  reads both once a second while it shows (`checkAccess`, which sets nothing unless it
  changed). Continue is never held back: the first recording asks again. Closing the
  window opens the workspace; only "Open OneHertz" writes `onboardingDone`. Motion: all
  three pages are laid out at once and the ones not shown wait a window's width to the
  side (`pagePlace`; no hit testing, hidden from VoiceOver), so a page change is each part
  of a page sliding by itself (`staged`, on `Motion.page`, each part `Motion.pageStagger`
  after the one before; a leaving page goes nearly as one) and a press on the way turns
  round from where it is. No transition is used: a removed view's transition cannot know
  the direction. The welcome page's parts rise in once (`Arriving`; a tool's picture
  starts arrived), a frame of the strip springs to size as it is saved, and the glow and
  the clock's dot beat once a second. The count is the page's own state and stops on
  another page and in a window that is not in front. None of it moves with Reduce Motion.
  A control on a page not shown can still take keyboard focus with full keyboard access
  on. Its switch
  is `PaneSwitchStyle` in the control family (the system's goes grey offscreen and in a
  window not in front). `OnboardingTests` holds the rules; the `welcome*` scenes draw
  every page and each permission state. Seen in the running app (60 fps captures): the
  welcome page's parts arriving at launch, the strip's beat, Continue and Back sliding the
  pages both ways, four presses within a second ending on the right page. Not seen there:
  an Allow (the tick springing in), Quit & Reopen, the appearance and presence changes,
  finishing, Show Welcome…,
  and the states before a grant, which need a Mac that has not allowed the dev build.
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
  such a tool cannot do in the background: send a ⌘-shortcut (⌘ with a digit was seen to
  arrive, 2026-12-11; ⌘, was refused; those stay on
  `WorkspaceShortcutTests` unless the maintainer hands over the screen). With the whole
  screen the tool's ⌘-shortcuts reach the app, but its Escape key was seen not to: ask the
  maintainer to press Escape. The menu-bar panel cannot be opened or captured in the
  background (the app lists only its window). With the whole screen it can: bring the
  app forward first, move the pointer to the screen's top edge so a hidden menu bar
  comes down, read the item's place from a capture of the bar and click it; the tool's
  own picture of the screen leaves out the system's rim and shadow round the panel, and
  other apps' windows. After a relaunch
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
