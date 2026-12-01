# Previews: card thumbnails and the live preview (2026-12-01)

Measured on an Apple M5 Pro (15 cores) with macOS 27.2, with `previews-probe.swift` built
by `swiftc -O` together with `Sources/OneHertzCore`, two runs (A and B). Synthetic frames
only. The timing master is 5120 × 2880, written by `MasterWriter` as the recorder writes
it: HEVC Main 4:4:4 10, quality 0.75, a keyframe every 60 frames, 130 frames, 62 KB a frame.

## Live preview: `FramePreview.image`, 5120 × 2880 to 480 × 270

20 conversions of one frame in each run. The slowest is the first call of the process.

| Format | Run | Median | Fastest | Slowest |
|---|---|---|---|---|
| `xf44` 10-bit 4:4:4 | A | 3.3 ms | 3.0 ms | 38.7 ms |
| `xf44` 10-bit 4:4:4 | B | 3.5 ms | 3.0 ms | 40.5 ms |
| `420v` 8-bit 4:2:0 | A | 2.3 ms | 2.2 ms | 10.5 ms |
| `420v` 8-bit 4:2:0 | B | 2.1 ms | 1.9 ms | 2.8 ms |

A 1-pixel black and white checkerboard, 5120 × 2880 to 480 × 270: 2,376 sampled pixels,
min 128, max 128.

## Card thumbnail: `Thumbnail.image`, 640 px, 30 s tolerance

Five calls at each second, each with a new asset. Every picture 640 × 360, 8-bit,
`kCGColorSpaceDisplayP3`.

| Second asked for | A median | B median |
|---|---|---|
| 0 | 46.2 ms | 45.7 ms |
| 5 | 41.0 ms | 42.9 ms |
| 30 | 37.2 ms | 39.4 ms |
| 55 | 44.1 ms | 40.3 ms |
| 59 | 37.8 ms | 42.5 ms |
| 61 | 34.5 ms | 44.1 ms |
| 90 | 35.9 ms | 40.1 ms |
| 119 | 35.6 ms | 43.6 ms |
| 129 | 39.4 ms | 44.4 ms |
| All 45 calls | 37.8 ms (32.5 to 107.8) | 43.0 ms (36.8 to 97.6) |

An earlier run with a 5 s tolerance, medians of five: 49.2 ms at 0, 45.9 at 5, 203.8 at
30, 40.8 at 55, 43.9 at 59, 44.0 at 61, 204.3 at 90, 43.5 at 119, 101.2 at 129.

## Tolerance

`AVAssetImageGenerator` alone, 640 px, three calls at each of the nine seconds above.

| Tolerance | A median | A slowest | B median | B slowest |
|---|---|---|---|---|
| 0 s | 192.7 ms | 351.3 ms | 199.4 ms | 356.8 ms |
| 5 s | 44.4 ms | 204.8 ms | 41.1 ms | 210.5 ms |
| 30 s | 33.9 ms | 38.7 ms | 39.3 ms | 48.3 ms |

## Colour

Flat Display P3 frames stored as the capture stores them (BT.601; full range for `xf44`,
limited for `420v`), tagged P3 / sRGB / BT.601. The middle pixel drawn into 8-bit Display
P3; the same in both runs.

| Patch | Wanted | Preview `xf44` | Preview `420v` | Thumbnail, 4:4:4 and 4:2:2 masters |
|---|---|---|---|---|
| grey 0.5, 0.5, 0.5 | 127.5, 127.5, 127.5 | 127, 128, 127 | 127, 127, 127 | 127, 127, 127 |
| red 0.80, 0.25, 0.20 | 204.0, 63.75, 51.0 | 204, 64, 50 | 205, 64, 52 | 204, 64, 51 |
| blue 0.25, 0.35, 0.85 | 63.75, 89.25, 216.75 | 63, 89, 217 | 65, 90, 217 | 64, 89, 217 |
| pink 0.9, 0.5, 0.7 | 229.5, 127.5, 178.5 | 230, 128, 178 | 229, 128, 178 | 229, 127, 178 |

The same `xf44` frames tagged BT.709: grey 127, 127, 127; red 216, 77, 48; blue 59, 94,
222; pink 238, 140, 179. Untagged: the BT.601 values above.

`AVAssetImageGenerator`'s own picture of these masters: 16 bits a channel, colour space
"kCGColorSpaceICCBased; kCGColorSpaceModelRGB; QuickTime 'nclc' Video (12,13,6)", no name.
