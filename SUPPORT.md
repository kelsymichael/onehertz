# OneHertz help

OneHertz takes one full-resolution picture of your screen every second and saves them as a
movie, so a whole day fits in a short time-lapse. Pick what you came to do.

- [Install OneHertz](#install-onehertz)
- [Let OneHertz record your screen](#let-onehertz-record-your-screen)
- [Record](#record)
- [Choose which display to record](#choose-which-display-to-record)
- [Watch or share a recording](#watch-or-share-a-recording)
- [Make one video of several clips](#make-one-video-of-several-clips)
- [Find a clip again](#find-a-clip-again)
- [Find your recordings](#find-your-recordings)
- [Change how OneHertz looks and where it shows](#change-how-onehertz-looks-and-where-it-shows)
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

The first time, a short welcome asks for the two permissions below and lets you choose how
OneHertz looks and where it shows. Once you finish it, opening the app opens its window.
OneHertz also sits in the menu bar as **● Rec**; click it for a small panel with the same
clips.

## Let OneHertz record your screen

1. On the welcome's **Two permissions** page, press **Allow…** beside Screen Recording. If
   you skipped the welcome, press **Record** and macOS asks then.
2. When macOS asks, choose **Open System Settings**.
3. Under Privacy & Security > Screen & System Audio Recording, switch on **OneHertz**.
4. Press **Quit & Reopen** in the welcome, or quit OneHertz and open it again. macOS
   applies the permission only when the app starts.

The first time you record after that, macOS may ask once more whether OneHertz can record
your screen directly; choose **Allow**. macOS repeats this question about once a month for
apps that record the whole screen. OneHertz can't turn it off.

The other permission, **Notifications**, is how OneHertz tells you that a recording stopped
by itself, or that you left one paused.

## Record

1. Press **Record** at the top of the window or in the menu-bar panel, or press ⌘R there.
2. Work as usual. The dot in the menu bar turns red and the time counts up (**● 0:04**),
   and the recording appears first among the clips, marked **Live**.
3. Press **Stop Capture** when you're done. OneHertz finishes the movie in a moment.

To stop for a while and keep the same clip, press **Pause**, then **Resume**, beside the
stop button. In the window that button shows only a pause or play symbol. No picture is
taken while it's paused, and the dot turns orange. If you forget, OneHertz reminds you
after 10 minutes, half an hour and an hour.

A still screen costs almost nothing: OneHertz repeats the last picture until something
changes. Quitting OneHertz while it records stops the recording and saves it first.

## Choose which display to record

OneHertz records your main display (set in System Settings > Displays) unless you choose
another.

1. Connect the display you want to record.
2. Click **Stats & Display** at the top of the window.
3. Pick the display from the menu there. In the menu-bar panel the same menu is under
   **Record**. There is a menu only when more than one display is connected.

OneHertz remembers that choice for your next recordings. After a restart, or after
reconnecting a display, check the display's name beside **Record** (under it in the
menu-bar panel). While your chosen display is disconnected, OneHertz records your main
display instead. You can't change the display during a recording: stop, choose, and record
again.

## Watch or share a recording

Each clip shows a picture from the recording, the app and window you used most (**Figma ·
Menubar UI**), when it started and how long it ran. In the window's grid it also shows how
long it will play (**32 min → 32 s**).

1. Click a clip. The inspector, on the right, shows its details. If it's hidden, press
   **Inspect** in the bar under the clips, or ⇧⌘B.
2. Choose a speed. At **60×** an hour plays in a minute, at **120×** in 30 seconds; there
   are also **240×** and **480×**.
3. Press **Export**. OneHertz makes a small copy: 1080p, about 10 to 30 MB per recorded
   hour at 60×, less at the faster speeds. On an M5 Pro it took about 18 seconds per
   recorded hour. This is the copy to send to someone.
4. Play it in the inspector, or with the round button on the clip's picture in the grid, or
   press **Open** to watch it in your video player.

To do it in one go, double-click a clip (anywhere but its round play button), or click it
once in the menu-bar panel: OneHertz makes the copy if there is none yet, then opens it.
Right-click a clip for the other speeds, for **Show in Finder**, and for **Original** at 60
or 120 fps, which keeps every frame at full size and is as large as the recording. Copies
are saved beside the recording and never replace anything.

### Time away is left out of copies to share

If you leave your Mac, the copies you share skip that time. They leave out:

1. any two minutes or more when nobody touched the keyboard or pointer **and** nothing
   moved on screen;
2. any time the screen was locked.

Where a long gap was, the copy holds the last frame for a second, darkened, with how much
time was skipped, for example **+27 min**. Anything that keeps moving keeps its stretch: a
render you are watching, a reply streaming in, even a small spinner. Something that changes
less often than about every 20 seconds, such as the menu-bar clock, doesn't count.

The recording itself keeps every frame. To watch all of it, right-click the clip and choose
**Original**.

## Make one video of several clips

- **A day's clips:** press **One Video** on the day's heading, in the grid. Days show only
  when the clips are sorted by newest or oldest.
- **Clips you pick:** ⌘-click each one, or ⇧-click to select a run of them. Drag them into
  the order you want in the inspector, then press **Export as One Video**.

The clips themselves stay as they are. **Made Videos**, in the sidebar, lists every video
made this way.

## Find a clip again

- **Filter:** type an app you used, the title a clip shows, or the time it started in
  **Filter clips…** above the clips (⌘F). The **Filter** menu beside it narrows by app,
  day, length and more.
- **Name it:** type a **Title** in the inspector. Leave it empty for the automatic one.
- **Mark it:** press **Mark as Favorite** in the inspector. **Favorites**, in the sidebar,
  lists them.
- **Group it:** press **+** beside **Projects** in the sidebar to make a project, then
  choose it from the inspector's **Project** menu.

The two buttons at the right end of the filter's row, above the clips, show them as a grid
by day or as a table you can sort.

## Find your recordings

Everything is in `~/Movies/onehertz`, one folder per recording, named for when it started.
**Finder**, at the top of the window, takes you there. Videos made of several clips are in
its `Sessions` folder.

In a recording's folder:

1. `master.mov` is the recording itself, one frame per second at your display's full size.
2. `context.jsonl` has one line per frame: which app was in front, the title of its front
   window (for a browser, that is the page title), seconds since your last input, how many
   keys, clicks and scrolls there were since the line before (and, for clicks and scrolls
   that software made and not you, its name), and about how many pixels of the screen
   changed. After a pause, those counts include the pause. It never records which keys you
   press, and it doesn't read web addresses.
3. The rest is any copies you made, any title, favorite or project you gave the clip, and
   small files about the recording. [BUILDING.md](docs/BUILDING.md#what-a-recording-holds)
   lists them all.

Window titles are there so you can see later what you worked on. A title is kept as the app
shows it, so it can hold words you typed, such as a search. Titles stay on your Mac: a copy
you share holds only the picture. To stop logging them, turn off **Log window titles** in
Preferences. That takes effect with the next recording; the one in progress and those
already made keep theirs.

OneHertz never uploads a recording. Updating or removing it never touches this folder, so
back it up like any other. To delete a recording, choose **Show in Finder to Delete…** in
the inspector and delete its folder there; OneHertz never deletes one itself.

## Change how OneHertz looks and where it shows

Open **Preferences** at the foot of the sidebar, or press ⌘,. Under **Appearance**, choose
**Light** or **Dark**, or **Auto** to follow macOS. **Show in Dock** and **Show in menu
bar** choose where OneHertz shows; one of the two always stays on. Press **Done** to go
back.

## Open OneHertz when you log in

1. Open **Preferences** (⌘,).
2. Turn on **Open at Login**. If macOS asks, allow OneHertz in System Settings > General >
   Login Items & Extensions.

## Keep OneHertz up to date

OneHertz updates itself; you don't need to download it again.

1. On its second launch, OneHertz asks whether to check for updates automatically. Choose
   either; **Check for Updates Automatically**, in Preferences, changes it later.
2. To check now, press **Check for Updates** in Preferences. Once a check finds nothing
   newer, it reads **Up to date**; press it to check again.
3. When a new version is found, press **Install Update**, then **Install and Relaunch**.

If you let OneHertz install updates automatically, it downloads them by itself and installs
them the next time you quit it. If you're recording, an update waits until you stop. When a
daily check finds an update while you're busy, the foot of the sidebar offers **Update to**
the new version, and the dot in the menu bar takes your Mac's accent colour (blue, unless
you changed it) once you're not recording.

A check only asks GitHub for the newest version. Like any download, it shows GitHub your IP
address, and that it came from OneHertz and which version. It sends nothing about you or
your recordings. See [CHANGELOG.md](CHANGELOG.md) for what changed.

## Remove OneHertz

1. If you turned on **Open at Login**, turn it off in Preferences, then quit OneHertz.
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

**A clip says "cut short" or "not closed".** The recording ended before you stopped it.
*Cut short* means macOS stopped the capture, for example because the display it was
recording was disconnected. *Not closed* means OneHertz couldn't finish the movie: it
crashed or was forced to quit, the Mac lost power, or the disk was full. The last few
seconds were not saved. Everything before that is there; press **Record** to start a new
one.

**An update fails or never arrives.** Press **Check for Updates** (or **Up to date**) in
Preferences to see what went wrong. You can always install the newest version by hand from
the [latest release](../../releases/latest); your recordings are unaffected.

**"OneHertz can't be opened."** Download it again from the [latest
release](../../releases/latest). Every release is signed, and notarized by Apple, so macOS
doesn't block it. The first time, macOS may ask whether to open an app downloaded from the
internet; choose **Open**.

## Ask a question or report a problem

- Questions and bugs: open an issue on this repository's **Issues** tab. Say which version
  you have (it's at the foot of Preferences) and what you expected to happen.
- Security problems, such as anything that could let recordings leave your Mac: report them
  privately as [SECURITY.md](SECURITY.md) describes, not in a public issue.
