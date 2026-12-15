# Changes

What changed in each version of OneHertz, newest first. A version's section is also its
release note: the update window and the GitHub release both show it. Changes that are in
the source but not yet in a download are listed under Unreleased.

## Unreleased

## 0.12.0 (alpha), 2026-12-15

- **Glass only where something floats.** The header and the sidebar are one frame around
  the clips, see-through to what is behind the window, and the sidebar runs to the
  window's edge, as sidebars do again on macOS 27. The bar for a selected clip is the one
  glass surface, and it has a shadow so it reads as lifted off the clips. The Record
  button is solid again: on the glass header it looked switched off whenever the window
  was not in front. The header's Finder and Stats & Display labels are in the text
  colour: accent blue was faint on the frame.
- **Record is solid in the menu-bar panel.** It was a pale grey there, as if it were
  switched off, in the one place most presses of it are made, and its red dot was
  dulled. Both are clear now, in light and in dark.
- **The clip actions are over the clips.** The filter field, the sort and the grid or
  list switch moved from the window's toolbar to the bar directly over the clips, beside
  Filter and View: next to what they change. Made Videos, which none of them acted on,
  no longer shows them.
- **Stats & Display is easier to read.** The popover is wider, has a solid ground (a
  clip's picture behind it used to colour the figures) a shade off the clips behind it,
  so its edge and its three figures stand out, is as tall as what it holds so the last
  app is no longer cut off, and its small text is darker. An app's row lights under the
  pointer and says it can be clicked to filter. A click on Stats & Display with the
  popover open closes it; it used to open straight back.
- **A welcome on first launch.** A new window says what OneHertz does, shows the two
  permissions it needs (Screen Recording and notifications) with what each is for, and
  lets you pick light or dark and whether the app shows in the Dock, the menu bar or
  both. "Show Welcome…" in Preferences opens it again.

## 0.11.0 (alpha), 2026-12-11

- **Glass on the window's frame.** The header, the sidebar, the bar for a selected clip
  and the One Video button are glass. The sidebar is a panel of its own inside the
  window, and the selection bar floats over the clips, which scroll on under it.
- **A day is one surface.** A day's heading, timeline and clips sit on one rounded
  surface, open or closed, so it is plain which day made which clips.
- **Preview and order for several clips.** With several clips selected the inspector
  previews one of them (click a row or a strip segment to pick it), and you can drag the
  rows into the order the video should play them.
- **One look for controls.** Buttons, menus and switches share one shape and two sizes, in the
  window and the menu-bar panel. The speed of a copy is one row of segments in the
  inspector, with a tick on each speed already made.
- **Favorites.** Mark a clip as a favorite from the inspector or a right-click. Favorites get a
  star and their own list in the sidebar.
- **Projects.** Make projects in the sidebar, each with a name and a colour, and put a
  clip in one from the inspector or a right-click. A project lists its clips; you can
  rename, recolour or remove it, and removing it keeps the clips.
- **Your own titles.** Type a title for a clip at the top of the inspector. Leave it
  empty to go back to the automatic one. Search finds both.
- **How long it plays, on the card.** A card's badge now reads "32 min → 32 s": how long
  was recorded, and how long it plays at the speed you have chosen.
- **The list is a table.** The list layout is one row per clip with Title, Date, Length,
  Size and Copies. Click Date, Length or Size to sort by it, and again to turn the order
  round. No day headings, folded rows or made videos in between: just the clips.
- **Calmer days in the grid.** Every day starts open. Videos made of a day are a small
  "5 videos" menu on the day's heading instead of a stack of rows, and clips under a
  minute wait behind a quiet line after the day's clips instead of a bar above them. A
  new View menu keeps three choices: Fold Clips Under a Minute, Collapse Earlier Days
  and Timeline.
- **A timeline for each day.** Under a day's heading, a track from morning to night shows
  when each clip was recorded, coloured by the app in front. Click a block to select its
  clip.
- **Record is always in the window's header.** Record, Pause, Stop, the recording's clock
  and today's total sit in the toolbar in a wide window and in a row under it in a narrow
  one, whatever panels are open. "Stats & Display" opens the live preview, the display
  picker and the overview.
- **The left panel is the library.** "All Clips" and "Made Videos" choose what the window
  lists; Made Videos shows every video made of several clips in one place. The panel's
  foot gives the library's size on disk, Preferences and Quit.

## 0.10.0 (alpha), 2026-12-10

- **A made video has an inspector.** Click a "One video" row to see what went into it: how
  long was recorded, how long it plays and at what speed, its clips in order, with Play
  and Show in Finder. The day's "One Video" button now says its speed too
  ("→ 1 min 37 sec at 60×"), so the playing time is not mistaken for the recorded time.
- **Panels that glide.** The sidebar and the inspector slide in and out instead of
  jumping, and the clips take the room as they go. A second press on the way turns them
  round. With Reduce Motion on they change at once, as before.
- **One video, easier to find.** A day's heading now has a bordered button that says what
  it makes ("One Video · 10 clips → 1 min at 60×"). Videos you have made show as a row at the
  head of their day, with Play and Show in Finder, and the button reads "Open One Video"
  when that day's video already exists.
- **More filters.** The Filter menu adds Day (Today, Yesterday, Last 7 days), Length,
  Display when you record more than one, and Agent input.
- **Short clips show and hide.** A day's clips under a minute sit behind a row right under
  the heading that reads "Show 3 clips under a minute" and, once open, "Hide".
- **The bar under the clips stands out.** With the inspector hidden, the selected clip's
  bar has its own surface in light and dark, and its buttons look like buttons.
- **Filter chips.** In the window, clicking an app under "Apps in front" now adds a chip
  under the clips header instead of typing into the filter field. A chip matches the app
  exactly, several apps can be on at once, and a Filter menu adds "Has copy" and "Not
  closed". Chips combine with the text filter; Escape or "Clear All" takes them off.
- **Speed sits with the clips.** In the menu-bar panel the playback speed moved from the
  capture side to the clips header ("60×"), since it only affects playing and exporting.
  The header still shows how many clips there are and their total size.
- **The inspector shows the recording in progress.** Selecting the clip being recorded
  shows the live picture, as the sidebar and the clip's card do.
- **Stats & Display opens from its button.** With the sidebar hidden, the popover now
  hangs from the button that opened it, and the button shows when it is open.
- **Hands on, hands off.** The inspector shows how much of a clip you drove and how much
  went on without keyboard or pointer input while the screen kept changing: an agent
  working, a build, something playing. A strip the length of the clip shows where, with
  the apps that were in front. It is an estimate from the clip's own log, and nothing new
  is recorded for it. Older clips, from before the log measured how much of the screen changed, have no estimate. `hz hands <folder>` prints the same.
- **Agent clicks are counted.** New recordings note, each second, how many clicks and
  scrolls were posted by software and which program posted them, so a tool that takes the
  pointer shows as "Agent input" in the inspector. It needs no new permission and reads
  no positions or keys. Typing by such a tool is not told apart from yours.
- In the menu-bar panel, the stop button keeps its margins beside Pause and Resume, and
  the display's name no longer looks like a button when there is nothing to choose.

## 0.9.0 (alpha), 2026-12-09

- **A day's clips as one video.** In the window, each day's heading has "Export as One
  Video": it makes one share video of the clips under it, in the order they were
  recorded, at your chosen speed, and shows it in Finder. The video is a new file in
  `Movies/onehertz/Sessions`; the clips stay as they are. With a filter on, it takes the
  clips the filter leaves. Clips from a display of another shape are fitted in with
  black bars.
- **Pick the clips yourself.** ⌘-click adds a clip to the selection or takes it out, and
  ⇧-click selects every clip from the last one you clicked to this one. With two or more
  selected, the inspector and the bar under the clips show how many and how long, the
  clips in the order the video will play them, and one "Export as One Video". It works
  across days and in a list sorted by length or size. Escape clears the selection.
- **Pause a recording and go on in the same clip.** While recording, a Pause button sits
  beside Stop Capture, in the window and under the menu-bar item. Paused, nothing is
  captured and the clock stands still; Resume goes on in the same clip, so one sitting
  with breaks is one clip instead of several. The menu-bar item turns orange while paused.
  If you forget a paused recording, OneHertz reminds you after 10 minutes, half an hour
  and an hour.
- **Click an app to see its clips.** In the window, each app under "Apps in front" is now
  a button: click it and the clips are filtered to the ones that used that app; click it
  again, press Escape or use Clear Filter to see every clip. Typing an app's name in the
  filter finds the same clips.
- **A clip now counts every app you really used in it**, not only the one in front the
  longest: any app in front for a minute or more, and always the clip's top app, so a
  short clip still has one. The filter used to find only the clips an app led.
- **The window's panels follow its width.** Make the window narrower and the inspector,
  then the sidebar, step out of the way; make it wider and the ones you left open come
  back. A panel you closed stays closed. Opening a panel in a window too narrow for it
  makes the window wider, as a Finder window does.

## 0.8.0 (alpha), 2026-12-09

- **Fixed: OneHertz could quit in the middle of a recording.** Drawing the time in the
  menu bar could fail in a way the earlier fix did not catch. The cause is found and gone.
- **Fixed: a recording you just stopped showed no picture** until the window was reopened.
- **Fixed: the window's close, minimise and zoom buttons sat too low.**
- **Fixed: ⌘B and ⌘, could stop working after you typed in the filter.** ⌘B hid the
  sidebar but would not bring it back.
- **Show in the Dock, the menu bar, or both.** Two new checkboxes in Preferences. The menu
  bar stays the default; the last one that is on cannot be turned off.
- **A three-pane window.** The window is now a workspace: a sidebar with the recorder, the
  clips in the middle and an inspector for the clip you pick. A click selects a clip and a
  double-click plays it. The inspector shows the clip's picture, plays its share copy in
  place and makes one when there is none. A bar under the clips stands in for the
  inspector while it is hidden. Show or hide the sidebar with ⌘B and the inspector with
  ⇧⌘B; the choice is kept. The menu-bar panel is unchanged.
- **The window adapts to narrow widths.** The bar under the clips, the toolbar and the
  strip give up words and then labels for icons instead of squeezing, and the window can
  be narrower when the sidebar or the inspector is hidden.
- **Play a clip where it is.** A card's round button plays its share copy in the card's
  picture. One clip plays at a time, and it stops when you scroll away, filter, sort or
  close the window.
- **Lighter with a large library.** Selecting, hovering and typing in the filter no
  longer redo the whole list; the search reads each log once; pictures load for the clip
  you stopped on first; a player is made only when you press play; a hidden window does
  nothing each second.
- **Search.** ⌘F filters the clips by what was on screen. It reads each recording's log
  and never decodes a picture. "Clear Filter" brings every clip back.
- **One share speed.** The speed you pick applies to every clip. A made copy's button
  reads "Open 120×" and plays it.
- **Show in Finder to Delete…** reveals a recording's folder so you can delete it
  yourself. OneHertz still deletes nothing.
- **The display's name.** A new recording notes which display it was made on, in its
  `session.json` on this Mac. It is never in a share copy.

## 0.7.2 (alpha), 2026-12-07

- **Lighter while it records.** Every second of a recording, OneHertz redrew its whole
  window to move the clock on: it sorted every clip, regrouped them by day and added up
  the overview again. Now only the clock, the counts and the preview are redrawn, so a
  long library costs nothing extra while you record.
- **The live preview is made only when you can see it.** The newest frame was converted
  for the preview every two seconds of a recording, even with the window and the menu
  closed. It now waits until one of them is on screen, and shows a fresh frame as soon as
  it is.
- **Less memory while recording.** To measure how much of the screen changed each second,
  OneHertz held on to the previous full-size frame as well as the newest one. It now keeps
  only the samples it compares, about 2 MB on a 5K display, which took the recorder's
  memory down by about a sixth in a two-minute test. A recording also lets go of its last
  frame as soon as it stops or fails.
- **Clip pictures come sooner after launch.** A clip's picture waited until the time away
  in every recording had been measured. Each picture now starts as soon as its own clip is
  measured, the clips you can see first. Pictures you have scrolled past are the ones let
  go when many are loaded, no longer the newest.

## 0.7.1 (alpha), 2026-12-07

- **The notice about notifications goes away once you allow them.** While recording,
  OneHertz says so when macOS will not show its notifications, because then it cannot tell
  you that a recording stopped by itself. It decided that once, when the recording started,
  so the notice stayed up after you had allowed notifications in System Settings. It now
  asks macOS again when you come back to OneHertz and every few seconds of a recording:
  the notice goes within seconds of allowing them, comes back if you turn them off, and
  never outlasts the recording it was about. It also appears only when notifications are
  really turned off, not when macOS could not be asked.
- **Each release is checked once more for paths from the Mac that built it.** The finished
  disk image is opened and searched, the app inside it and the window layout, before
  anything is published.

## 0.7.0 (alpha), 2026-12-04

- **An overview of what you have recorded, above the clips.** A strip at the top of the
  clips shows today, the last 7 days, your streak of days in a row and a bar for each of
  the last 14 days. Click it, or the chart button in the header (⌘I), and it opens in place
  with the total recorded and how much of it you were there for, the average and longest
  clip, the hours of the day you record in, and the apps that were in front the longest.
  The window and the menu-bar panel each remember whether it is open. It is worked out on
  this Mac from your recordings' own logs and shows app names only.
- **Clips by day.** Sorted by date, the clips sit under **Today**, **Yesterday** and the
  days before, each with how much was recorded that day. Several clips of under a minute
  on one day fold into a single row you can open.
- **Clips that read at a glance.** A clip now leads with what was on screen, and its
  picture carries one thing: how long the recording ran (**22 min**, not the seconds its
  copy plays). The line under it gives the time, then small tags: an orange **not closed**
  for a recording that was cut off, and a blue one for each copy it already has (**60×**,
  **120×**, **Full**). The share menu ticks the same copies: a ticked item plays at once,
  the others are made first. Size and the copy's length are in the tooltip, and the list
  still shows the size.
- **Sort the clips.** The arrows beside the grid and list buttons sort by newest, oldest,
  longest or largest. A recording in progress stays on top, and the order is kept.
- **Open the window when you want it.** The menu-bar panel has a window button at the
  top (⌘O) that opens OneHertz in a window you can move and keep open. The window still
  opens at launch, when you open OneHertz again from Finder or Spotlight, and when
  something needs a look.
- **The window resizes.** Drag it larger and the clips take the room, in more columns. Its
  size and place are kept. The panel under the menu-bar item stays the size it was.
- **OneHertz no longer quits in the middle of a recording.** On macOS 27.2 the system
  could fail while drawing the menu-bar item's time, and that ended the app with the movie
  still open. It happened only while recording, because that is when the item is redrawn
  every second. OneHertz now catches that failure: the item shows its dot without the time
  for a second, and the recording goes on.
- **OneHertz tells you when a recording stops by itself.** A notification with a sound
  says so when a recording is cut short (the display went away, the disk filled, no frame
  was saved for 30 seconds). The same notification still arrives, within about half a
  minute, if OneHertz itself crashes, hangs or is force-quit while recording: macOS holds
  it ready and OneHertz only keeps it back while frames are being saved. The next time
  OneHertz opens it says when that recording ends. macOS asks once whether OneHertz may
  show notifications; say yes, or OneHertz cannot warn you.
- **A recording that was not closed gets its length back.** If OneHertz quits or the Mac
  loses power mid-recording, everything up to the last few seconds is in the movie.
  Such a clip used to say "Not closed cleanly, so it has no length yet". It now shows its
  length and plays like any other. `hz recover <folder>` writes the missing summary.
- **Making a copy can no longer end the app** when the system refuses the encoder at the
  last moment; the copy fails with a message instead.
- **Making a copy can no longer wait for ever.** Now and then the system never answered
  when a copy handed it the next frame, and the copy sat there with no error. A copy now
  stops after 30 seconds without a frame taken and says why; make it again from the menu.
- **Quit waits at most 30 seconds.** Quitting while a copy was being made could wait for
  the whole copy.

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
