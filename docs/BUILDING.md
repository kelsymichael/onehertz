# Building OneHertz

For people working on OneHertz or running it from source. To use the app, download it
from the [latest release](../../../releases/latest) and see [SUPPORT.md](../SUPPORT.md).

You need macOS 27 on a Mac with Apple silicon, and Xcode 27: the app icon is compiled by
`actool`, which the Command Line Tools leave out.

## The app

```sh
script/build_app.sh --run
```

This builds `dist/OneHertz-<build time>/OneHertz.app` and opens it. The build is called
**OneHertz Dev** (bundle id `design.kelsy.onehertz.dev`), so it never shares a Screen
Recording grant with a downloaded OneHertz. Both read the same recordings in
`~/Movies/onehertz`. Every build lands in a new folder and earlier ones stay in `dist/`, so
you can go back to one.

- **Signing.** Without a signing identity the build is signed ad hoc, and macOS asks for
  Screen Recording again after each build. To keep the grant, put the name of a certificate
  from your keychain in `.local/signing-identity`, or in `ONEHERTZ_SIGNING_IDENTITY`.
- **Permission.** The welcome window asks for Screen Recording, or the first Record does if
  you skip it. Allow it in System Settings, then quit and reopen the app: macOS applies the
  grant only to a fresh launch.
- **If OneHertz is already running**, the script leaves it alone and prints the command that
  opens the new build. Quit the old one first; it finishes saving what it is recording.
- **Updating a dev build.** Check for Updates in Preferences (it may already read Up to
  date; press it all the same) compares the checkout with the running app, uncommitted edits
  included, and builds it if they differ. It pulls nothing. Restart to Update then opens the
  new build. Builds from source never check for releases.

`swift build` and `swift test` work as in any package. The tests use synthetic frames and
never capture the screen.

## The icon

[`Sources/OneHertzApp/AppIcon.icon`](../Sources/OneHertzApp/AppIcon.icon) is an
[Icon Composer](https://developer.apple.com/icon-composer/) document with default, dark,
clear and tinted appearances. Open it there to change it; the next build picks it up. The
README's `docs/media/icon-*.png` are flat drawings of the same layers.

## The command line

`hz` records and exports without the app.

```sh
swift build -c release
.build/release/hz record                                        # until Ctrl-C
.build/release/hz export ~/Movies/onehertz/<start time> --share # a small video to share
.build/release/hz export ~/Movies/onehertz/<start time>         # full size, no re-encoding
```

- `hz record` records the main display. The first recording asks for Screen Recording for
  the app that launched it, such as Terminal.
- `hz export --share` makes a 1080p H.264 copy at 60 fps, with time away left out. `--speed`
  is 60, 120, 240 or 480 times the recording's. On two real recordings of a 5K display it
  came to 9 and 32 MB per recorded hour, and took about 18 seconds per recorded hour.
- `hz export` alone copies the compressed frames and changes only their timing (`--fps 60`
  or `120`). It loses nothing, and the copy is as large as the recording.
- `hz session` joins several recordings into one video, `hz recover` writes the missing
  summary of one that was cut off, and `hz hands` estimates how much of one had hands on.

`hz --help` lists every option. It never overwrites or deletes a file.

## What a recording holds

Each recording is a folder in `~/Movies/onehertz`, named for when it started.

| File | What it is |
|---|---|
| `master.mov` | One frame per second at the display's own pixel size: hardware HEVC, 4:4:4 10-bit where the Mac's encoder has it. |
| `context.jsonl` | One line per frame: the time, the app in front, its window's title, seconds since the last input, how many keys, clicks and scrolls there were (and how many of the clicks and scrolls software posted, with its name), and about how many pixels changed. It never records which keys, and it reads no web addresses. |
| `session.json` | The display's name and size, the encoder profile and the start time. |
| `summary.json` | Frames and length, written when the recording is closed. |
| `notes.json` | A title, favorite or project you gave the clip. Each change is a new numbered file. |
| `share-….mp4`, `timelapse-….mov` | Copies you made. A new one never replaces an old one. |

A window title is kept as the app gives it. A browser's is the page's title, so it can hold
the words of a search. Log window titles in Preferences, or `hz record --no-titles`, leaves
titles out. None of this is in a copy you share, which holds only the picture.

## Going further

- [AGENTS.md](../AGENTS.md): how every part works, and the rules a change must keep.
- [research/](../research): the measurements behind those choices.
- [RELEASING.md](RELEASING.md): how a signed, notarized release is made.
