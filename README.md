# onehertz

One full-resolution screen capture per second, recorded straight into a movie with context about what was on screen.

## Download

Download `OneHertz.dmg` from the [latest release](../../releases/latest), open it and drag OneHertz to Applications. It needs macOS 27 on a Mac with Apple silicon. Each release is signed with a Developer ID and notarized by Apple, so it opens without a warning.

## Privacy

OneHertz makes no network connections. Everything it records stays in `~/Movies/onehertz` on your Mac:

- `master.mov`, one frame of your main display per second;
- `context.jsonl`, one line per frame with the frontmost app's bundle id and name, seconds since your last input, and how many keys, clicks and scrolls happened in that second. It never records which keys, window titles, typed text or URLs.

Screen Recording permission is asked for once, by macOS, the first time you record.

## The app

```sh
script/build_app.sh --run
```

This builds a dev copy, `dist/OneHertz-<build time>/OneHertz.app`, named **OneHertz Dev** (bundle id `design.kelsy.onehertz.dev`) so it never shares a Screen Recording grant with a downloaded OneHertz, and opens it if no OneHertz process is already running. OneHertz lives in the menu bar (a record icon) and opens a small window whenever you launch it, since a crowded menu bar can hide new icons. The window and the menu have the same controls: Record or Stop, and your recent recordings with buttons to play each at 60 or 120 fps or show it in Finder. Quitting while recording closes the movie first.

The first Record asks for Screen Recording permission. Allow OneHertz in System Settings, then quit and reopen it: macOS applies the permission only to a fresh launch.

### The icon

The app icon is [`Sources/OneHertzApp/AppIcon.icon`](Sources/OneHertzApp/AppIcon.icon), an [Icon Composer](https://developer.apple.com/icon-composer/) document: a tick dial with a red bead at twelve, on the newest of a stack of captured frames, with default, dark, clear and tinted appearances. Open it in Icon Composer to change it. `script/build_app.sh` compiles it into the bundle with `actool`, which comes with Xcode, so the next build or **Check for Updates…** picks up an edit. OneHertz has no Dock icon; you'll see it in Finder, Spotlight, the Screen Recording list in System Settings, and notifications.

### Updating without losing recordings

A downloaded OneHertz updates by downloading the newest disk image and replacing the app in Applications; recordings in `~/Movies/onehertz` are never touched. Automatic updates are planned (see [docs/RELEASING.md](docs/RELEASING.md)).

In a dev build, click **Check for Updates…**, then **Restart to Update** when the build is ready. This compares the current local source with the running build, including uncommitted changes. If they match, it shows “Up to date” without building again. Otherwise it builds the checkout without downloading or pulling source changes. You can keep recording during the build; restart finishes recordings and playback copies before opening the new app. **Build Log** shows progress and any errors. The checkout must remain at its original location, and Xcode and the signing certificate must be available. Builds launched directly by Xcode do not contain the source-location resource; use the script below to create a packaged app first.

Recordings and playback copies live in `~/Movies/onehertz`, independently of the app bundle. A new build reads the same library; no import, move or migration is needed. The recent list shows only the newest eight recordings; Open Recordings Folder shows the full library.

1. Run `script/build_app.sh --run` to build the current checkout into a new, dated app folder.
2. If OneHertz is already running, the script keeps it running and prints the exact command for opening the new build. Choose **Quit** in the old app and wait for it to finish saving recordings and playback copies, then run that command.
3. Open the new app's recordings list to see your existing recordings.

Earlier builds remain available in `dist/` for rollback. Open an earlier build after quitting the current one. Keep `.local/signing-identity` (or `ONEHERTZ_SIGNING_IDENTITY`) unchanged so updates use the same signing certificate and bundle identifier. Ad hoc builds may need Screen Recording permission again. Updating the app is separate from backing up `~/Movies/onehertz`.

The menu-bar mark is a pulse-shaped **h** with a status glyph: hollow circle for ready, filled circle for recording, dots for starting, square for saving, right arrow for making a playback copy, down arrow for building an update, up arrow for an update ready to restart, circular arrow for restarting, and exclamation mark for a notice. Recording and saving take priority while an update builds. Pause is not currently supported.

## The command line

```sh
swift build -c release
.build/release/hz record                 # until Ctrl-C; writes ~/Movies/onehertz/<start time>/
.build/release/hz export ~/Movies/onehertz/<start time> --fps 120
```

`hz record` writes three files into a new folder:

- `master.mov`: every captured frame at the display's own pixel size, hardware HEVC 4:4:4 10-bit, each frame at its capture time.
- `context.jsonl`: one line per frame with the frontmost app, idle seconds and input counts. No window titles, typed text or URLs.
- `session.json`: display, size, encoder profile and start time. `summary.json` is added on a clean stop.

`hz export` makes `timelapse-<fps>fps.mov` beside the master. It copies the compressed frames and only changes their timing, so it takes milliseconds and loses nothing.

`hz` never overwrites or deletes a file. The first recording asks for Screen Recording permission for the app that launched it.

## Releasing

`script/release.sh` makes the signed, notarized `OneHertz.dmg` for a release. [docs/RELEASING.md](docs/RELEASING.md) has the one-time setup and the steps.

## License

MIT. See [LICENSE](LICENSE). To report a security problem, see [SECURITY.md](SECURITY.md).
