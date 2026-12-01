# OneHertz help

OneHertz takes one full-resolution picture of your screen every second and saves them as a
movie, so a whole day fits in a short time-lapse. Pick what you came to do.

- [Install OneHertz](#install-onehertz)
- [Let OneHertz record your screen](#let-onehertz-record-your-screen)
- [Record](#record)
- [Watch or share a recording](#watch-or-share-a-recording)
- [Find your recordings](#find-your-recordings)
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
2. Work as usual. The menu-bar icon shows a filled dot, and the window counts time, frames
   and size.
3. Press **Stop** when you're done. OneHertz finishes the movie in a moment.

A still screen costs almost nothing: OneHertz repeats the last picture until something
changes. Quitting OneHertz while it records stops the recording and saves it first.

## Watch or share a recording

Each recording in the window has a play button, a menu of other copies, and a folder button.

- **Play button**: makes a small copy that plays an hour in a minute (1080p, about 10 to
  30 MB per recorded hour) and opens it. The first time takes about 18 seconds per
  recorded hour; after that it opens at once. This is the copy to send to someone.
- **The menu beside it**: the same copy at 120×, 240× or 480× for a quicker look, or
  **Original** at 60 or 120 fps, which keeps every frame at full size and is as large as
  the recording.
- **Folder button**: shows the recording in Finder.

Copies are saved beside the recording and never replace anything.

## Find your recordings

Everything is in `~/Movies/onehertz`, one folder per recording, named for when it started.
**Open Recordings Folder** in the window takes you there; the window lists only the newest
eight.

Each folder holds:

1. `master.mov`, the recording itself, one frame per second at your display's full size;
2. `context.jsonl`, one line per frame: which app was in front, seconds since your last
   input, and how many keys, clicks and scrolls happened in that second. It never records
   which keys, window titles, typed text or web addresses;
3. any copies you made.

Nothing leaves your Mac. Updating or removing OneHertz never touches this folder, so back
it up like any other.

## Keep OneHertz up to date

OneHertz updates itself; you don't need to download it again.

1. On its second launch, OneHertz asks whether to check for updates automatically. Choose
   either; **Check automatically** in the window changes it later.
2. To check now, press **Check for Updates…**.
3. When a new version is found, press **Install Update**, then **Install and Relaunch**.

If you let OneHertz install updates automatically, it downloads them by itself and installs
them the next time you quit it. If you're recording, an update waits until you stop. When a daily check finds an update
while you're busy, the menu-bar icon shows an up arrow and the window offers it.

A check only asks GitHub for the newest version. See [CHANGELOG.md](CHANGELOG.md) for what
changed.

## Remove OneHertz

1. Quit OneHertz.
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

**An update fails or never arrives.** Press **Check for Updates…** to see Sparkle's
message. You can always install the newest version by hand from the
[latest release](../../releases/latest); your recordings are unaffected.

**"OneHertz can't be opened."** Download it again from the
[latest release](../../releases/latest). Every release is signed and notarized by Apple, so
macOS opens it without a warning.

## Ask a question or report a problem

- Questions and bugs: open an issue on this repository's **Issues** tab. Say which version
  you have (it's in the app's Finder info) and what you expected to happen.
- Security problems, such as anything that could let recordings leave your Mac: report them
  privately as [SECURITY.md](SECURITY.md) describes, not in a public issue.
