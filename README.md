<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/media/icon-dark.png">
    <img src="docs/media/icon-light.png" width="144" alt="The OneHertz icon: a white dial with a red bead at twelve, on a small stack of captured frames">
  </picture>
</p>

<h1 align="center">OneHertz</h1>

<p align="center">
  <strong>Records your Mac’s screen one frame a second,<br>so an afternoon of work plays back in a minute.</strong>
</p>

<p align="center">
  <a href="../../releases/latest/download/OneHertz.dmg"><strong>Download for macOS 27</strong></a>
  &nbsp;·&nbsp; <a href="SUPPORT.md">Help</a>
  &nbsp;·&nbsp; <a href="CHANGELOG.md">What’s new</a>
  &nbsp;·&nbsp; <a href="https://kelsy.design">kelsy.design</a>
</p>

<p align="center">
  <a href="https://kelsy.design">
    <picture>
      <source media="(prefers-reduced-motion: reduce)" srcset="docs/media/demo-still.webp">
      <img src="docs/media/demo.webp" width="880" alt="A short demo: OneHertz records a screen once a second, sorts the clips by day and app, and shows where the time went">
    </picture>
  </a>
</p>

Most of a day at a computer leaves no trace. You keep the finished file and lose the four hours that led to it. OneHertz keeps the hours: a native Mac app that takes a full-resolution picture of your screen every second and writes it straight into a movie.

## What it does

- **Records in the background.** Leave it on all day if you like. In tests, an hour of a 5K screen took 100 to 650 MB.
- **Plays it back fast.** An hour in a minute at 60×, a whole day at 480×, as a small 1080p video with your time away left out. Several recordings can become one.
- **Sorts itself.** Every recording becomes a clip, grouped by day and named for the app and window you used most. Search, filter, favorite, or put clips in projects.
- **Shows where the time went.** Time per app and time of day, plus an estimate of how much you did by hand and how much ran without you.

## Privacy

OneHertz sends your recordings nowhere. There is no account and no analytics, and it never records sound. Everything stays in `~/Movies/onehertz` on your Mac: the movie, and [a small log](docs/BUILDING.md#what-a-recording-holds) of the app in front, its window title and how many keys, clicks and scrolls there were. It counts keys but never records which ones, and you can turn titles off. It goes online only to check for updates and download them, when you allow it or ask.

## How it’s made

Swift and SwiftUI, on ScreenCaptureKit and AVFoundation.

- **Straight into one movie.** Frames go to the Mac’s hardware video encoder as they are captured. In [early tests](research/2026-11-18/master-bench), the same screens saved as PNGs took about 30 times the space.
- **Measured first.** [`research/`](research) holds the dated experiments behind the colour, the file sizes and the hardest bugs, including [one that proved an idea wrong](research/2026-12-10/agent-input).
- **It never deletes or overwrites a recording.** A test reads the source and fails on the calls that could.
- **A crash costs seconds.** The movie is saved in five-second pieces, and a notification tells you if a recording stops by itself.

## Try it

1. [Download OneHertz](../../releases/latest/download/OneHertz.dmg) and drag it to Applications. It needs macOS 27 and Apple silicon, and is notarized by Apple.
2. Open it and allow Screen Recording when it asks, then [reopen it](SUPPORT.md#let-onehertz-record-your-screen).
3. Press **Record**.

It is an early alpha, so expect rough edges. To build it yourself, run `script/build_app.sh --run`; [docs/BUILDING.md](docs/BUILDING.md) covers that and `hz`, the command-line recorder.

Designed and built by [kelsy.design](https://kelsy.design). [MIT licensed](LICENSE).
