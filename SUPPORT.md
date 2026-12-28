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

OneHertz lives in the menu bar as **● Rec**, and opens its window whenever you open the
app, in case a crowded menu bar hides it. It has no Dock icon.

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
2. Work as usual. In the menu bar the dot turns red and the time counts up (**● 0:04**).
   In the window, the picture at the top shows what is being recorded, how long it has
   run and how long its video will play (**5:49**, **6 s video**), and the recording
   appears first among the clips, marked **Live**.
3. Press **Stop Capture** when you're done. OneHertz finishes the movie in a moment.

A still screen costs almost nothing: OneHertz repeats the last picture until something
changes. Quitting OneHertz while it records stops the recording and saves it first.

## Choose which display to record

OneHertz records the display with the menu bar unless you choose another. The button under
**Record** names the display it will record.

1. Connect the display you want to record.
2. Click the display button. It shows arrows when there is more than one display to
   choose from.
3. Pick the display. OneHertz records it from now on. While it's disconnected, OneHertz
   records the display with the menu bar instead.

You can't change the display during a recording: stop, choose, and record again.

## Watch or share a recording

Your recordings are on the right of the window, newest first, as **Clips**. Each shows a
picture from the recording, how long its video plays (**37 s**), its size, when it
started, and the app and window you used most (**Figma · Menubar UI**). Point at one for
how long it ran. The two buttons beside **Clips** show them as a grid of pictures or as a
compact list.

- **Click a clip** to play it: OneHertz makes a small copy (1080p, about 10 to 30 MB per
  recorded hour) and opens it. The first time takes about 18 seconds per recorded hour;
  after that it opens at once. This is the copy to send to someone.
- **Share button**, which appears when you point at a clip: the same copy at 60×, 120×,
  240× or 480×, or **Original** at 60 or 120 fps, which keeps every frame at full size and
  is as large as the recording.
- **Folder button**, beside it: shows the recording in Finder.
- **Right-click** a clip for all of these.

**Speed**, on the left, sets how fast the copy a click opens plays: at 60× an hour plays in
a minute, at 120× in 30 seconds. The line above it says how long an hour plays, and the
clips' lengths follow it. Copies are saved beside the recording and never replace
anything.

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
**Finder**, at the top of the clips, takes you there. Beside **Clips** you see how many
there are and their total size.

Each folder holds:

1. `master.mov`, the recording itself, one frame per second at your display's full size;
2. `context.jsonl`, one line per frame: which app was in front, the title of its front
   window (for a browser, that is the page title), seconds since your last input, how
   many keys, clicks and scrolls happened in that second, and about how many pixels of
   the screen changed. It never records which keys, typed text or web addresses. Window
   titles are there so you can see later what you worked on. They stay in this file on
   your Mac: a copy you share holds only the picture. To stop logging them, turn off
   **Log window titles** in Preferences; recordings already made keep theirs;
3. any copies you made.

Nothing leaves your Mac. Updating or removing OneHertz never touches this folder, so back
it up like any other.

## Change how the window looks

Click the gear beside **OneHertz** at the top left of the window (or press ⌘,) for
Preferences. Under **Appearance**, choose **Light** or **Dark**, or **Auto** to follow
macOS. Press **Done** to go back.

## Open OneHertz when you log in

1. Click the gear beside **OneHertz** at the top left of the window.
2. Choose **Open at Login**. If macOS asks, allow OneHertz in System Settings > General >
   Login Items & Extensions.

Choose it again to turn it off.

## Keep OneHertz up to date

OneHertz updates itself; you don't need to download it again. Preferences (the gear at
the top left of the window) shows where updates stand.

1. On its second launch, OneHertz asks whether to check for updates automatically. Choose
   either; **Check for Updates Automatically**, in Preferences (the gear at the top
   left), changes it later.
2. To check now, press **Check for Updates** in Preferences. Once a check finds nothing
   newer, it reads **Up to date**; press it to check again.
3. When a new version is found, press **Install Update**, then **Install and Relaunch**.

If you let OneHertz install updates automatically, it downloads them by itself and installs
them the next time you quit it. If you're recording, an update waits until you stop. When a daily check finds an update
while you're busy, the dot in the menu bar turns blue and the left of the window offers
**Update to** the new version, above **Quit**.

A check only asks GitHub for the newest version. Like any download, it shows GitHub your IP
address, and that it came from OneHertz and which version. It sends nothing about you or
your recordings. See [CHANGELOG.md](CHANGELOG.md) for what changed.

## Remove OneHertz

1. If you turned on **Open at Login**, turn it off (in Preferences, the gear at the top left),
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

**An update fails or never arrives.** Press **Check for Updates** (or **Up to date**) in
Preferences to see Sparkle's message. You can always install the newest version by hand from the
[latest release](../../releases/latest); your recordings are unaffected.

**"OneHertz can't be opened."** Download it again from the
[latest release](../../releases/latest). Every release is signed and notarized by Apple, so
macOS opens it without a warning.

## Ask a question or report a problem

- Questions and bugs: open an issue on this repository's **Issues** tab. Say which version
  you have (it's in the app's Finder info) and what you expected to happen.
- Security problems, such as anything that could let recordings leave your Mac: report them
  privately as [SECURITY.md](SECURITY.md) describes, not in a public issue.
