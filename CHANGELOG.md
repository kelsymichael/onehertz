# Changes

What changed in each version of OneHertz, newest first. A version's section is also its
release note: the update window and the GitHub release both show it. Changes that are in
the source but not yet in a download are listed under Unreleased.

## Unreleased

## 0.3.0 (alpha), 2026-12-01

- **Copies small enough to share.** The play button on a recording now makes a 1080p copy
  that plays an hour of recording in a minute, roughly 10 to 30 MB per recorded hour, and
  opens it. The menu beside it offers faster versions (120×, 240× and 480×) and the
  full-size Original at 60 or 120 fps. A copy takes about 18 seconds per recorded hour,
  and the row shows how far it has got.
- **Original copies play at full speed.** QuickTime Player played 120 fps copies as slow
  motion; now they play straight through, and scrubbing shows the right frame. Older
  copies are left as they are: the next time you open one, OneHertz makes a fresh copy
  beside it.
- **A clearer install window.** Opening the disk image shows OneHertz and the
  Applications folder side by side, with a dial and an arrow showing where to drag it.

## 0.2.0 (alpha), 2026-11-30

The first downloadable release.

- **Updates itself.** Check for Updates… in the window or the menu installs a new version
  without downloading the disk image again. Updates are signed, and recordings are never
  touched.
- **Asks before it checks.** On its second launch OneHertz asks whether to check for
  updates automatically; "Check automatically" in the window changes that at any time. A
  check only asks GitHub for the newest version.
- **Never cuts a recording short.** An update you choose to install while recording waits
  until you stop.
- Signed with a Developer ID and notarized by Apple. Needs macOS 27 on Apple silicon.

## 0.1.0 and earlier

Source only, with no download: the recorder (one full-resolution frame of the main display
per second, into a 10-bit HEVC master with a line of context per frame), `hz record` and
`hz export`, and the menu-bar app with its icon.
