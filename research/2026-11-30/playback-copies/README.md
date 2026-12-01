# Playback copies: lost keyframes and slow-motion playback (2026-11-30)

Measured on macOS 27.2 with a real 2201-frame master (5120x2880, HEVC 4:4:4 10-bit, a
keyframe every 60 frames) and the 60 and 120 fps copies `hz export` made from it.

## Every frame of a copy was marked as a keyframe

| File | Frames | Keyframes |
|---|---|---|
| master | 2201 | 37 |
| 60 fps copy, before the fix | 2201 | 2201 |
| 120 fps copy, before the fix | 2201 | 2201 |
| 60 and 120 fps copies, after | 2201 | 37 |

Counted with `ffprobe -select_streams v:0 -show_entries packet=flags`. The copies had no
`stss` box at all. The compressed frames were always the master's, byte for byte (the same
MD5 over the video packets of all three files, before and after).

Effect: seeking to frame 777 of the old 60 fps copy and decoding one frame gave a
different picture from decoding to it from the start; ffmpeg logged missing reference
pictures. In the fixed copy both decodes give the same picture.

Cause: `CMReadySampleBuffer(dataBuffer:formatDescription:sampleProperties:)` keeps the
sizes and timings of the sample properties it is given and drops their per-sample
attachments, which is where `NotSync` and `DependsOnOthers` live. `attachments-probe.swift`
shows it, and what holds: setting `sampleProperties.attachments` on the buffer after it
is made (cases A and B). Passing them to either initialiser does not (cases C and D).

    swiftc -O attachments-probe.swift -o <new folder>/probe && <new folder>/probe <a master.mov>

The probe only reads.

## Apple's players slow down a movie of 85 fps or more

`AVMetadataIdentifiers.h` in the macOS 27.2 SDK: "QuickTime Player and Photos will by
default play video with frame rates of 85 fps or higher in slow motion", and a movie-level
item, `com.apple.quicktime.full-frame-rate-playback-intent` (UInt8, 1 = full rate), that
players "may use".

600-frame stream copies of the master, opened in QuickTime Player:

| Clip | Real length | QuickTime shows | Slow-motion strip |
|---|---|---|---|
| 120 fps, no metadata | 5.0 s | 00:14 | yes |
| 120 fps, intent = 1 | 5.0 s | 00:05 | no |
| 90 fps, no metadata | 6.7 s | 00:19 | yes |
| 60 fps, no metadata | 10.0 s | 00:10 | no |

The slowed part is roughly the middle 70% at quarter speed, with the start and end at full
speed. A slow-motion sidecar (`.AAE`, `com.apple.video.slomo`) written for a 357-frame
120 fps copy held one region, 0.44625 s to 2.52875 s of 2.975 s (15% to 85%), at rate
0.25. The lengths QuickTime showed are a little shorter than a hard cut at 15% and 85%
gives (15.5 s and 20.7 s for the two slowed clips above), so the speed probably ramps at
the edges of the region.

Not checked: 100 fps, intent = 0, and Photos. The sidecars come from Photos' import and
share path, and whether Photos honours the metadata is unknown.

The metadata adds about 3 KB to a copy (61,842,894 to 61,846,058 bytes at 120 fps).
