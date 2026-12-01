# Time away: telling a walk-away from watching something render (2026-12-01)

Measured on two real recordings of a 5120x2880 display (HEVC 4:4:4 10-bit masters, read
through copies), with frame-by-frame pixel differences at full resolution and the
masters' packet sizes from `ffprobe`. Only numbers are recorded here.

- **away**: 2201 frames. Ten minutes of work, then 1192 seconds with no input and the
  screen untouched, then 396 seconds locked (the Mac locked itself after 20 minutes
  without input), then a few seconds at the lock screen and back to work.
- **busy**: 3454 frames of work across several apps while things generate. The longest
  time without input is 32 seconds; it never locks.

## The screen tells them apart

Pixel change between consecutive frames, counting pixels whose 8-bit luma moved by more
than 24 (compression noise on a still screen never moved one by more than 12):

| Stretch with no input | Seconds | Changed pixels per second |
|---|---|---|
| A pane rendering or streaming | 8 to 16 | 46,000 to 270,000 |
| A status line with an elapsed-time counter | 12 | 300 to 1,600 |
| An agent's working spinner (about 30 px) | 8 to 21 | 290 to 560 |
| Reading, screen still | 31 | 0 |
| Walked away | 1192 | 0 |

The away recording's "fresh" frames in that stretch (96 of 1200 were delivered as new by
ScreenCaptureKit) were pixel-identical re-deliveries, so a frame being new is not a change.
No caret blink and no menu-bar clock tick showed up in any no-input stretch; a caret seen
when the person came back was 70 to 140 px. An animated mascot in one app moved 2,000 to
4,000 px a second; it counts as something happening.

While locked, ScreenCaptureKit delivered no frames: one dimmed wallpaper frame repeated for
392 seconds. The lock screen (clock, account picture and name, password field) was
captured for 3 frames as the person returned and typed. The stream never stopped.

## Frame sizes, for recordings without a measurement

Bytes per compressed frame by position after a keyframe:

| Frames | Still | Changed |
|---|---|---|
| keyframe | 137 KB to 1.4 MB | 0.7 to 1.1 MB |
| 1 to 5 after one | 1,014 B to 29 KB (settling) | 3.4 KB and up |
| 6 and later | 782 to 2,400 B | 1,143 B to 526 KB |

At a 2,000-byte line, with a keyframe and the five frames after it unread: 0 of 1,429 still
frames in the away recording read as changed; in the busy one 1 of 62 still frames did and
6 of 141 changed frames read as still (small changes on flat backgrounds). So bytes are a
coarse vote. The rule needs 120 quiet frames in a row, and one changed frame with another
within 20 frames breaks a run, so a moving spinner keeps its stretch; the clock, once a
minute, does not.

## Result

The rule finds frames 600 to 2194 of the away recording as one span (26 min 35 s) and
nothing in the busy one. Its 120x share copy goes from 1101 frames (18.4 s) to 363 (6.0
s: 5.1 s of work and a 1-second hold marked "+27 min"); the busy one's 60x copy keeps all
3454 frames.

The live measurement compares one luma sample in 16; on a 5120x2880 4:4:4 10-bit frame it
takes 0.6 ms in a release build and 24 ms in a debug one, once per new frame.
