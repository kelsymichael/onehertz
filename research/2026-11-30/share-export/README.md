# Share export: sizes, speed, colour and the encoder's limits (2026-11-30)

Measured on an Apple M5 Pro with macOS 27.2, with `hz export --share` from a release build
and four throwaway probes in this folder. The two masters are real recordings of a
5120x2880 display (HEVC 4:4:4 10-bit), read through copies:

- **quiet**: 2201 frames, 1503 of them repeats of a still screen, 61,958,841 bytes.
- **busy**: 2861 frames, none repeated, 514,933,357 bytes.

## Size and time

The default is 1080p H.264 High at quality 0.56, 60 fps, a keyframe every 120 frames, no
frame reordering.

| Master | Speed | Frames | Plays for | Bytes | Encode time |
|---|---|---|---|---|---|
| quiet | 60x | 2201 | 36.7 s | 5,443,192 | 11.3 s |
| quiet | 120x | 1101 | 18.4 s | 3,792,858 | 11.2 s |
| quiet | 240x | 551 | 9.2 s | 2,590,089 | 11.2 s |
| quiet | 480x | 276 | 4.6 s | 1,742,287 | 11.3 s |
| quiet | 60x at 1440p | 2201 | 36.7 s | 8,056,324 | 13.6 s |
| busy | 60x | 2861 | 47.7 s | 25,515,013 | 14.5 s |
| busy | 120x | 1431 | 23.9 s | 17,128,587 | 14.5 s |
| busy | 240x | 716 | 11.9 s | 10,899,162 | 14.5 s |
| busy | 480x | 358 | 6.0 s | 6,593,573 | 14.5 s |
| busy | 60x at 1440p | 2861 | 47.7 s | 40,230,008 | 17.5 s |

- Per recorded hour at 60x: 8.9 MB (quiet) to 32.1 MB (busy), where the re-timed
  "Original" copy is 101 MB and 648 MB. The share copy is 11 and 20 times smaller.
- About 18 seconds of work per recorded hour (18.5 and 18.2), whatever the speed: every
  frame of the master is decoded, and only the frames kept are encoded.
- A faster copy is smaller, but not in proportion: the frames kept differ more from each
  other. At 480x the quiet copy is a third of the 60x one with an eighth of the frames.
- Two runs of the whole table gave the same bytes for every file.

`ffprobe` of the copies: `h264`, High, level 4.2 (5.1 at 1440p), `yuv420p`, range `tv`,
`bt709` / `iec61966-2-1` / `bt709`, 60 fps, no B-frames, keyframes at 0, 2, 4, … seconds.

Without `AVVideoExpectedSourceFrameRateKey` the encoder wrote level 4.0 at 1080p, which
allows 30 fps at that size, and 5.0 at 1440p. The bytes were the same with and without it.

## Colour

The master is Display P3 primaries, the sRGB curve and a BT.601 matrix at full range. The
copy says BT.709 primaries and matrix, the sRGB curve, limited range, and the pixels have
to be converted to match. Flat patches written into a synthetic master, exported at the
master's own size and decoded, 8-bit Y / Cb / Cr at the middle of the picture:

| Patch (P3 R'G'B') | Expected, converted | Seen | If only relabelled |
|---|---|---|---|
| grey 0.5, 0.5, 0.5 | 125.5 / 128.0 / 128.0 | 126 / 128 / 128 | 125.5 / 128.0 / 128.0 |
| red 0.80, 0.25, 0.20 | 87.3 / 107.3 / 205.3 | 88 / 108 / 205 | 95.6 / 108.3 / 190.1 |
| blue 0.25, 0.35, 0.85 | 95.6 / 190.6 / 107.6 | 96 / 191 / 108 | 95.9 / 186.6 / 111.7 |
| pink 0.9, 0.5, 0.7 | 146.1 / 141.8 / 180.4 | 146 / 142 / 180 | 147.3 / 140.1 / 170.7 |

The same values came out of masters in both 10-bit profiles. `expected-colours.py` is the
arithmetic for the two outer columns; it uses nothing from AVFoundation. The test
`shareCopyConvertsDisplayP3ToBT709` holds these patches to within 3 levels.

What makes it work: the reader is asked for `420v` (8-bit 4:2:0, limited range), and the
writer's settings carry the colour properties. Asked for the master's own 4:4:4 full-range
format instead, the same writer makes a full-range file.

## QuickTime Player

QuickTime Player's scripting interface reports a slow-motion clip at its stretched length,
so the length it reports says how it will play a movie:

| Movie | Frames, rate | Real length | QuickTime reports |
|---|---|---|---|
| quiet share copy, 60x | 2201 at 60 fps | 36.683 s | 36.683 s |
| quiet share copy, 480x | 276 at 60 fps | 4.600 s | 4.600 s |
| busy share copy, 60x | 2861 at 60 fps | 47.683 s | 47.683 s |
| control: a 120 fps copy made before copies carried the full-rate metadata | 103 at 120 fps | 0.858 s | 1.443 s |

The share copies carry no full-rate metadata and do not need it at 60 fps. The on-screen
controls were not looked at: they only appear under the pointer.

## No faststart: it leaves a second file behind

`AVAssetWriter.shouldOptimizeForNetworkUse = true` puts the index before the frames, which
lets a browser start playing before the download ends. `faststart-probe.swift`, three runs
each way, 240 frames:

| Setting | Top-level boxes | Files in the folder afterwards |
|---|---|---|
| off | `ftyp`, `mdat`, `moov` | `out.mp4` |
| on | `ftyp`, `moov`, `mdat` | `out.mp4` and `out.mp4.sb-9d416bd4-XXXXXX` |

The second file is as large as the frames (305,605 bytes beside a 307,546-byte movie), was
there from the start of writing, and was still there after the process had exited, in a
shell that could write anywhere. onehertz never deletes, so it could only leave one beside
every share copy. Faststart is off.

## The encoder's limits

`settings-probe.swift`, one case per process, H.264 in an `.mp4` writer with quality 0.56:

| Size | `canApply` | Result |
|---|---|---|
| 320x180, 1920x1080, 2560x1440, 3840x2160, 4096x2304 | true | High, levels 1.3, 4.0, 5.0, 5.1, 5.2 |
| 1671x1081 | true | written as 1670x1080 |
| 5120x2880 | false | making the input raises `NSInvalidArgumentException` |
| 1920x1080 with a profile H.264 does not have | false | the same exception |

The exception cannot be caught from Swift and ends the process, so the exporter asks
`canApply` first and never makes an input for settings that were refused.

`encoder-sessions-probe.swift` starts a number of H.264 encodes and holds them all open:

| At once | Outcome |
|---|---|
| 8, 16, 30, 32 | all finish |
| 33 | 32 finish, 1 refused by `canApply` |
| 40 | 32 finish, 8 refused |
| 60 | 32 finish and 28 refused in one run; the exception above in two others |

So the encoder serves 32 sessions. Past that `canApply` says no, and now and then it says
yes to a writer that then loses the race for the last session and raises. The message is
"Compression property Quality is not supported for video codec type avc1", the same as
for a size that is too large. The HEVC encoder has a limit as well: with some fifty tests
each writing its own master at once, one master writer was refused its settings.

The exporter therefore encodes two share copies at a time and makes the rest wait, and the
tests' master fixture takes turns too. Not measured: whether the 32 are counted per
process or across the whole Mac, and whether H.264 and HEVC share them.

## Not checked

- Photos, iOS, browsers and chat apps. Only QuickTime Player on this Mac was tried.
- Picture quality of the native encode. The quality setting comes from scores measured
  with ffmpeg's VideoToolbox encoder (0.56 scored VMAF 94 on a 1080p source); the native
  encoder's files are within 2% of ffmpeg's in size at the same setting.
- Frame reordering, which should save bytes at the same quality.
- An eight-core Mac. Times are from 15 cores.
