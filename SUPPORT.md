# OneHertz help

OneHertz takes one full-resolution picture of your screen every second and saves them as a
movie, so a whole day fits in a short time-lapse. Pick what you came to do.

- [Install OneHertz](#install-onehertz)
- [Let OneHertz record your screen](#let-onehertz-record-your-screen)
- [Record](#record)
- [Choose which display to record](#choose-which-display-to-record)
- [Watch or share a recording](#watch-or-share-a-recording)
- [Find your recordings](#find-your-recordings)
- [Open OneHertz when you log in](#open-onehertz-when-you-log-in)
- [Keep OneHertz up to date](#keep-onehertz-up-to-date)
- [Remove OneHertz](#remove-onehertz)
- [When something goes wrong](#when-something-goes-wrong)
- [Ask a question or report a problem](#ask-a-question-or-report-a-problem)

OneHertz needs macOS 27 on a Mac with Apple silicon. It is an early alpha, so expect rough
edges.

## Install OneHertz

1. Download `OneHertz.dmg` from the [latest release](../../releases/latest).
2. Open it. A window shows OneHertz and your Applications folder.
3. Drag OneHertz onto Applications.
4. Eject the disk image, then open OneHertz from Applications.

OneHertz lives in the menu bar, as a small **h** with a dot beside it, and opens its window
whenever you open the app, in case a crowded menu bar hides the icon. It has no Dock icon.

## Let OneHertz record your screen

macOS asks for permission the first time you record.

1. Press **Record**.
2. When macOS asks, choose **Open System Settings**.
3. Under Privacy & Security > Screen & System Audio Recording, switch on **OneHertz**.
4. Quit OneHertz from its window or menu and open it again. macOS applies the permission
   only when the app starts.

The first time you record after that, macOS may ask once more whether OneHertz can record
your screen directly; choose **Allow**. macOS repeats this question about once a month for
apps that record the whole screen. OneHertz can't turn it off.

## Record

1. Press **Record** in the window or the menu, or press ⌘R there.
2. Work as usual. The menu-bar icon shows a filled dot, and the card at the top of the
   window says **Recording** and counts time, frames and size.
3. Press **Stop** when you're done. OneHertz finishes the movie in a moment.

A still screen costs almost nothing: OneHertz repeats the last picture until something
changes. Quitting OneHertz while it records stops the recording and saves it first.

## Choose which display to record

OneHertz records the display with the menu bar unless you choose another. The card at the
top of the window names the display it will record, under **Ready to Capture**.

1. Connect the display you want to record.
2. Click the display's name in the card. It shows arrows when there is more than one
   display to choose from.
3. Pick the display. OneHertz records it from now on. While it's disconnected, OneHertz
   records the display with the menu bar instead.

You can't change the display during a recording: stop, choose, and record again.

## Watch or share a recording

Each recording in the window shows when it started, then how long it ran, how long its
copy plays and its size, for example `36:41 → 37 s · 62 MB`.

- **Play button**, on the left: makes a small copy that plays an hour in a minute (1080p,
  about 10 to 30 MB per recorded hour) and opens it. The first time takes about 18 seconds
  per recorded hour; after that it opens at once. This is the copy to send to someone.
- **Share button**, which appears when you point at a recording: the same copy at 60×,
  120×, 240× or 480×, or **Original** at 60 or 120 fps, which keeps every frame at full
  size and is as large as the recording.
- **Folder button**, beside it: shows the recording in Finder.
- **Right-click** a recording for all of these.

To make the play button open a faster copy, click the gear at the bottom of the window
and choose a **Play Button Speed**. Copies are saved beside the recording and never
replace anything.

### Time away is left out of copies to share

If you leave your Mac, the copies from the play and share buttons skip that time. They
leave out:

1. any two minutes or more when nobody touched the keyboard or pointer **and** nothing
   moved on screen;
2. any time the screen was locked.

Where a long gap was, the copy holds the last frame for a second, darkened, with how much
time was skipped, for example **+27 min**. Anything still moving keeps its stretch: a
render you are watching, a reply streaming in, even a small spinner. The row's length
counts the copy without the gaps.

The recording itself keeps every frame. To watch all of it, choose **Original** from the
share button.

## Find your recordings

Everything is in `~/Movies/onehertz`, one folder per recording, named for when it started.
**Recordings** at the bottom of the window takes you there. The window lists every
recording, newest first, with how many there are and their total size above the list.

Each folder holds:

1. `master.mov`, the recording itself, one frame per second at your display's full size;
2. `context.jsonl`, one line per frame: which app was in front, seconds since your last
   input, how many keys, clicks and scrolls happened in that second, and about how many
   pixels of the screen changed. It never records which keys, window titles, typed text
   or web addresses;
3. any copies you made.

Nothing leaves your Mac. Updating or removing OneHertz never touches this folder, so back
it up like any other.

## Open OneHertz when you log in

1. Click the gear at the bottom of the window.
2. Choose **Open at Login**. If macOS asks, allow OneHertz in System Settings > General >
   Login Items & Extensions.

Choose it again to turn it off.

## Keep OneHertz up to date

OneHertz updates itself; you don't need to download it again. The bottom of the window
shows where updates stand.

1. On its second launch, OneHertz asks whether to check for updates automatically. Choose
   either; **Check for Updates Automatically**, behind the gear at the bottom of the
   window, changes it later.
2. To check now, press **Check for Updates** at the bottom of the window. Once a check
   finds nothing newer, it reads **Up to date**; press it to check again.
3. When a new version is found, press **Install Update**, then **Install and Relaunch**.

If you let OneHertz install updates automatically, it downloads them by itself and installs
them the next time you quit it. If you're recording, an update waits until you stop. When a daily check finds an update
while you're busy, the menu-bar icon shows an up arrow and the bottom of the window offers
**Update to** the new version.

A check only asks GitHub for the newest version. See [CHANGELOG.md](CHANGELOG.md) for what
changed.

## Remove OneHertz

1. If you turned on **Open at Login**, turn it off (the gear at the bottom of the window),
   then quit OneHertz.
2. Move OneHertz from Applications to the Trash.
3. Optional: in System Settings > Privacy & Security > Screen & System Audio Recording,
   select OneHertz and press **−**.

Your recordings stay in `~/Movies/onehertz` until you delete them yourself.

## When something goes wrong

**OneHertz still asks for permission, but it's switched on in System Settings.**
macOS may be holding on to an older copy of OneHertz. Reset its entry and allow it again:

1. Quit OneHertz.
2. In Terminal, run `tccutil reset ScreenCapture design.kelsy.onehertz`.
3. Open OneHertz, press **Record**, and allow it again (see
   [Let OneHertz record your screen](#let-onehertz-record-your-screen)).

**"The recording was cut short."** macOS stopped the capture, for example because the
display it was recording changed. Everything up to that moment is saved; press
**Record** to start a new one.

**An update fails or never arrives.** Press **Check for Updates** (or **Up to date**) at
the bottom of the window to see Sparkle's message. You can always install the newest version by hand from the
[latest release](../../releases/latest); your recordings are unaffected.

**"OneHertz can't be opened."** Download it again from the
[latest release](../../releases/latest). Every release is signed and notarized by Apple, so
macOS opens it without a warning.

## Ask a question or report a problem

- Questions and bugs: open an issue on this repository's **Issues** tab. Say which version
  you have (it's in the app's Finder info) and what you expected to happen.
- Security problems, such as anything that could let recordings leave your Mac: report them
  privately as [SECURITY.md](SECURITY.md) describes, not in a public issue.
