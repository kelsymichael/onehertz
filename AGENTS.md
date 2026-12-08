# onehertz

A native macOS recorder that takes one full-resolution screen capture per second and
encodes it straight into a movie, with context about what was on screen. The reference
point is Hustl, which stores a PNG per second and encodes afterwards.

## Commands

- `swift build` builds the `OneHertzCore` library and the `hz` command.
- `swift test` runs the unit tests (Swift Testing).
- `swift run hz record --seconds 10 --out <new folder>` records the main display.
- `swift run hz export <folder> --fps 60` makes a playback copy without re-encoding.
- `swift run hz export <folder> --share` makes a small 1080p H.264 copy to share
  (`--speed 60|120|240|480`, `--height`, `--quality`).
- `swift run hz recover <folder>` writes the `summary.json` a recording never got because
  it was not closed (the app quit, the Mac lost power). It reads the master, never writes it.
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
- `swift run OneHertzSnapshots <new folder>` draws the app's views offscreen, in the light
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
  title rather than asking the window server again). No typed text or URLs. Titles are logged by default so the
  maintainer can see later what a clip was about; they stay in the recording's folder on
  this Mac and never go into anything shared (a share copy is only the picture; a summary
  for others names apps only). `ScreenRecorder.Options.logsWindowTitles` turns them off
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
  Its text is measured and drawn under `Guarded`: Core Text has raised from there, and the
  item is redrawn every second of a recording; when layout fails it shows the dot alone.
  A SwiftUI label keeps only one Text and one Image (a Shape or Circle is dropped, a symbol
  loses its colour, Text loses `monospacedDigit()`), and `.accessibilityLabel` / `.help` on
  it are ignored; the image's `accessibilityDescription` is what VoiceOver reads
  (`research/2026-12-01/menu-bar-item`).
- App: `RecorderModel` drives both the menu-bar item and a control window that opens at
  launch, on reopen (a crowded menu bar, the notch or Bartender can hide a new item), from
  the window button in the menu-bar panel (⌘O, `MenuActions.openWindow`) and when a notice
  needs a look. Both show `MenuPanel` in two panes: under the menu-bar item
  (`MenuPanel.Host.menu`) it is 584 x 470 pt; in the window (`.window`) that is its
  smallest size and it grows with the window, the clip grid adding columns. The window's
  frame is autosaved. The left pane (`CapturePane`) has the
  state, a preview card, Record / Stop Capture, the display picker
  (`ScreenRecorder.Options.displayID`, kept in user defaults; the main display when the
  chosen one is away), "Every 1 second" (fixed: the product is named for 1 Hz) and Speed,
  the share-copy speed a click plays (60x unless changed). The preview card shows the
  newest frame (`ScreenRecorder.preview()`, every 2 s) only while recording, and is made
  only while the window or the menu-bar panel is on screen (`WindowVisibility`, from the
  window's occlusion state; a recording runs all day with both closed); at rest it is
  a drawing of the display, never a live capture. The gear (⌘,) swaps the left pane for
  `PreferencesPane`: Appearance (Auto / Light / Dark, `NSApp.appearance`), Open at Login
  (`SMAppService.mainApp`, only from an app bundle), Log window titles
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
  more) into one row the person can open; by length or size the list is flat. This app's own recording in progress shows the live preview. Click plays the share copy; under the pointer a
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
- Before making an `AVAssetWriterInput`, ask the writer `canApply(outputSettings:)`: an
  input made with settings it refuses raises an exception. The Mac's
  hardware encoder serves 32 sessions at once and refuses the settings past that, so
  `ShareExporter` runs two encodes at a time through a `Gate`, and the tests' master
  fixture takes turns the same way.
- CI runs only on the Mac mini: `runs-on: [self-hosted, mini]`, one job per workflow, a
  `timeout-minutes`, artifacts only on failure. Never name a hosted runner.
- CI tests use synthetic frames. They must not capture the screen and must not need
  `ffmpeg`, which is not on the mini's non-interactive path.
- Screen-control tools cannot see a menu-bar-only app, and an open SwiftUI menu cannot be
  drawn offscreen. Check a view change with `OneHertzSnapshots`: read `labels.txt` first,
  then the `look/` copies. Check an open menu by its text. CI builds the tool but does not
  run it.
- Live capture and performance tests run locally on the MacBook. They need Screen
  Recording permission and the real display.
- `main` is protected by the required `test` check. Changes land through PRs.

## Research

`research/<date>/` holds dated measurement records and the throwaway sources that
produced them. They are evidence, not product code: add a new dated folder instead of
editing an old one.
