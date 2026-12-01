# Changes

What changed in each version of OneHertz, newest first. A version's section is also its
release note: the update window and the GitHub release both show it. Changes that are in
the source but not yet in a download are listed under Unreleased.

## Unreleased

## 0.6.0 (alpha), 2026-12-01

- **A two-pane window.** On the left: the app's state, a picture of what is being
  recorded with how long it has run and how long its video will play (**5:49 · 6 s
  video**), a big **Record** / **Stop Capture** button, the display to record, and
  **Speed** (60×, 120×, 240× or 480×, with how long an hour plays). On the right, every
  recording as a clip with a picture, how long its video plays, its size, when it started
  and the app and window you used most, as a grid of pictures or a compact list. Click a
  clip to play it; point at it for Share and Show in Finder. **Finder** opens the
  recordings folder.
- **Preferences**, behind the gear at the top left (⌘,): **Appearance** (Auto, Light or
  Dark, for OneHertz's own windows), Open at Login, Log window titles, Check for Updates
  Automatically, and the update status. They moved here from the gear at the bottom.
- **What you worked on.** New recordings log the title of the window in front each second (for a browser, the
  page title) beside the app's name, so you can see later what you worked on. The titles
  stay in the recording's folder on your Mac and a copy you share holds only the picture.
  **Log window titles** in Preferences turns this off.
- **The menu-bar window is solid.** On macOS 27 it let whatever was behind it show
  through, text included, which made it hard to read. It now has the same solid background
  as the window OneHertz opens at launch, in light and dark mode.
- **The menu-bar item shows what OneHertz is doing.** It reads **● Rec** when OneHertz is
  ready. While it records, the dot turns red and the time counts up (**● 0:04**), so you
  can see how long you've been recording without opening the window. An orange dot means
  something needs a look, such as a recording that was cut short; a blue one means an
  update is ready. VoiceOver reads the same.

## 0.5.0 (alpha), 2026-12-01

- **Share copies leave out time away.** When nobody touches the keyboard or pointer for
  two minutes and nothing moves on screen, or the screen is locked, the copy skips ahead
  and holds the last frame for a second, darkened and marked with the time skipped
  ("+27 min"). Anything still moving keeps its stretch, down to an agent's spinner, so a
  render you watch or a reply you wait for stays in. The recording itself keeps every
  frame, and the Original copies still play all of it. Each row's length counts the copy
  without the time away: a 37-minute recording that was 27 minutes away plays in 6
  seconds at 120×. Copies made before this keep their names and are not played again;
  the next one gets a new name.
- New recordings note how much of the screen changed each second, so the copy can tell
  watching from walking away. Older recordings are judged from the size of each frame in
  the recording, which is coarser.

## 0.4.0 (alpha), 2026-12-01

- **A new window.** A card at the top shows whether OneHertz is ready or recording, which
  display it records, and the Record button. Every recording is listed, newest first, with
  how many there are and how much space they take; the list scrolls. Each row shows how
  long the recording ran and how long its copy plays ("36:41 → 37 s"). Point at a row and
  its play button lights up, with Share and Show in Finder beside it; right-click a row
  for all of them. The bottom of the window has Recordings, the update status ("Up to
  date") and Quit. It follows light and dark mode.
- **Choose the display.** With more than one display connected, click the display's name
  under the status and pick the one to record. OneHertz remembers it.
- **Settings**, behind the gear at the bottom of the window: which speed the play button
  makes (60×, 120×, 240× or 480×), Open at Login, and Check for Updates Automatically,
  which moves here from the window.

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
