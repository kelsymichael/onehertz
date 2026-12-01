# onehertz

One full-resolution screen capture per second, recorded straight into a movie with context about what was on screen.

OneHertz is an early alpha (0.x). Expect rough edges, and behaviour may change between versions.

## Download

Download `OneHertz.dmg` from the [latest release](../../releases/latest), open it and drag OneHertz to Applications. It needs macOS 27 on a Mac with Apple silicon. Each release is signed with a Developer ID and notarized by Apple, so it opens without a warning. After that it updates itself: see [Updating](#updating-without-losing-recordings).

[SUPPORT.md](SUPPORT.md) walks through installing, permission, recording, sharing, updates and what to do when something goes wrong. [CHANGELOG.md](CHANGELOG.md) lists what changed in each version.

## Privacy

Everything OneHertz records stays in `~/Movies/onehertz` on your Mac:

- `master.mov`, one frame of your main display per second;
- `context.jsonl`, one line per frame with the frontmost app's bundle id and name, the title of its front window (for a browser, the page title), seconds since your last input, and how many keys, clicks and scrolls happened in that second. It never records which keys, typed text or URLs. Window titles are for your own record of what you worked on: they stay in that folder, a copy you share holds only the picture, and **Log window titles** in Preferences turns them off.

Screen Recording permission is asked for once, by macOS, the first time you record.

The only network connection a downloaded OneHertz makes is the update check, and only once you allow it: on its second launch it asks whether to check for updates automatically, and **Check for Updates Automatically**, in its Preferences (the gear in its window), turns that off again. A check asks GitHub for this repository's newest `appcast.xml`, once a day or when you click **Check for Updates** in its Preferences, and installing an update downloads `OneHertz.dmg` from the same release. Neither sends anything about you or your recordings: GitHub sees what any download shows, your IP address, and a user agent naming OneHertz, its version and Sparkle's. Builds you make yourself never check.

## The app

```sh
script/build_app.sh --run
```

This builds a dev copy, `dist/OneHertz-<build time>/OneHertz.app`, named **OneHertz Dev** (bundle id `design.kelsy.onehertz.dev`) so it never shares a Screen Recording grant with a downloaded OneHertz, and opens it if no OneHertz process is already running. OneHertz lives in the menu bar (● Rec, or a red dot and the time while it records) and opens a small window whenever you launch it, since a crowded menu bar can hide new icons. The window and the menu have the same two panes: on the left, a preview, Record or Stop Capture, the display to record and the play speed; on the right, all your recordings as clips, in a grid of pictures or a list. Click a clip to play it; point at it for a share menu of other copies and a button to show it in Finder. Quitting while recording closes the movie first.

The play button makes a small copy to share, a 1080p H.264 `.mp4` that plays an hour of recording in a minute, and opens it. That takes about 18 seconds per recorded hour, and the row shows how far it has got; afterwards the button opens the copy at once. The menu beside it lists every copy by how long it plays: the share copy at 60×, 120×, 240× and 480× the recording's speed, and **Original** at 60 or 120 fps, which keeps the master's full size and quality and is as large as the master. Copies are saved beside the master and are never replaced.

The first Record asks for Screen Recording permission. Allow OneHertz in System Settings, then quit and reopen it: macOS applies the permission only to a fresh launch.

### The icon

The app icon is [`Sources/OneHertzApp/AppIcon.icon`](Sources/OneHertzApp/AppIcon.icon), an [Icon Composer](https://developer.apple.com/icon-composer/) document: a tick dial with a red bead at twelve, on the newest of a stack of captured frames, with default, dark, clear and tinted appearances. Open it in Icon Composer to change it. `script/build_app.sh` compiles it into the bundle with `actool`, which comes with Xcode, so the next build or **Check for Updates** in a dev build picks up an edit. OneHertz has no Dock icon; you'll see it in Finder, Spotlight, the Screen Recording list in System Settings, and notifications.

### Updating without losing recordings

A downloaded OneHertz updates itself with [Sparkle](https://sparkle-project.org). Click **Check for Updates** at the bottom of its window or menu, or the **Update to** offer that appears there when a daily check has found one, then **Install and Relaunch**. Updates you allowed to install automatically wait until you quit OneHertz. While a recording runs, an update waits until you stop it. OneHertz installs only an update signed with the maintainer's update key, and an update replaces only the app: recordings in `~/Movies/onehertz` are never touched. [docs/RELEASING.md](docs/RELEASING.md) explains how releases are signed.

In a dev build, click **Check for Updates** in Preferences (the gear at the top left of the window), then **Restart to Update** when the build is ready. This compares the current local source with the running build, including uncommitted changes. If they match, it shows “Up to date” without building again. Otherwise it builds the checkout without downloading or pulling source changes. You can keep recording during the build; restart finishes recordings and playback copies before opening the new app. If the build fails, **Update failed** offers **Show Build Log** and **Try Again**. The checkout must remain at its original location, and Xcode and the signing certificate must be available. Builds launched directly by Xcode do not contain the source-location resource; use the script below to create a packaged app first.

Recordings and playback copies live in `~/Movies/onehertz`, independently of the app bundle. A new build reads the same library; no import, move or migration is needed. The window lists every recording as a clip; **Finder** above the clips opens the folder.

1. Run `script/build_app.sh --run` to build the current checkout into a new, dated app folder.
2. If OneHertz is already running, the script keeps it running and prints the exact command for opening the new build. Choose **Quit** in the old app and wait for it to finish saving recordings and playback copies, then run that command.
3. Open the new app's recordings list to see your existing recordings.

Earlier builds remain available in `dist/` for rollback. Open an earlier build after quitting the current one. Keep `.local/signing-identity` (or `ONEHERTZ_SIGNING_IDENTITY`) unchanged so updates use the same signing certificate and bundle identifier. Ad hoc builds may need Screen Recording permission again. Updating the app is separate from backing up `~/Movies/onehertz`.

The menu-bar mark is a pulse-shaped **h** with a status glyph: hollow circle for ready, filled circle for recording, dots for starting, square for saving, right arrow for making a playback copy, down arrow for building an update, up arrow for an update that is ready or available, circular arrow for restarting, and exclamation mark for a notice. Recording and saving take priority while an update builds. Pause is not currently supported.

## The command line

```sh
swift build -c release
.build/release/hz record                 # until Ctrl-C; writes ~/Movies/onehertz/<start time>/
.build/release/hz export ~/Movies/onehertz/<start time> --share
.build/release/hz export ~/Movies/onehertz/<start time> --fps 120
```

`hz record` writes three files into a new folder:

- `master.mov`: every captured frame at the display's own pixel size, hardware HEVC 4:4:4 10-bit, each frame at its capture time.
- `context.jsonl`: one line per frame with the frontmost app, its front window's title, idle seconds and input counts. No typed text or URLs.
- `session.json`: display, size, encoder profile and start time. `summary.json` is added on a clean stop.

`hz export --share` makes `share-1080p-60x.mp4` beside the master: H.264 at 60 fps, scaled to 1080p (a smaller recording keeps its size), with the screen's Display P3 colours converted to the BT.709 that every player expects. On two real recordings of a 5K display it came to 9 and 32 MB per recorded hour, against 101 and 648 MB for the master. `--speed 120`, `240` or `480` keeps every second, fourth or eighth frame, so the copy is shorter and smaller; `--height` and `--quality` change the size and the encoder's quality (0.56). The copy is always 60 fps: Apple's players treat a faster movie as a slow-motion clip.

`hz export` without `--share` makes `timelapse-<fps>fps.mov` beside the master. It copies the compressed frames and only changes their timing, so it takes milliseconds and loses nothing, and the copy is as large as the master. The copy is marked for full-rate playback, so QuickTime Player does not treat a 120 fps copy as a slow-motion clip.

`hz` never overwrites or deletes a file. The first recording asks for Screen Recording permission for the app that launched it.

## Releasing

`script/release.sh` makes the signed, notarized `OneHertz.dmg` for a release. [docs/RELEASING.md](docs/RELEASING.md) has the one-time setup and the steps.

## License

MIT. See [LICENSE](LICENSE). To report a security problem, see [SECURITY.md](SECURITY.md).
