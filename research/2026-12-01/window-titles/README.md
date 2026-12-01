# Window titles and session summaries: what they cost (2026-12-01)

Measured on the development MacBook with `main.swift`, compiled together with
`Sources/OneHertzCore` by `swiftc` (`-O`, and `-Onone` for a debug build), writing only into
a new folder of synthetic logs. It prints numbers only, never a title or an app name. The
process could read window names (Screen Recording allowed): 8 to 9 of 11 to 12 on-screen
windows had one, and the front app's title was found in 1,000 of 1,000 calls.

Two `-O` runs are given: a quiet one, and one while other builds and test runs shared the
machine, which roughly doubles every number.

## Reading the front window's title, once a second

`ContextLog.frontWindowTitle(of:)`: `CGWindowListCopyWindowInfo` with on-screen windows
only, then the first layer-0 window of the frontmost app with a name. 1,000 calls in a row.

| Build | Median | p99 | Max |
|---|---|---|---|
| `-O`, quiet | 142 µs | 495 µs | 4.7 ms |
| `-O`, loaded | 445 µs | 9.6 ms | 20.2 ms |
| `-Onone` | 151 µs | 2.4 ms | 4.5 ms |

A whole `ContextLog.sample` (front app, idle time, input counts) costs 0.2 to 0.6 µs
median without the title and 140 to 400 µs with it: the window list is all of the cost.
At one call a second on the recorder queue that is under 0.05 % of one core, and even the
worst call is 2 % of the one-second tick.

## Summing a session's log

`SessionContext.read(folder:)`: read `context.jsonl`, decode each line, count. Synthetic
logs written by `ContextLog` itself: eight apps in turn, 30 window titles, titles on nine
lines in ten, idle cycling from 0 to 399 seconds (so 30 % of lines count). 20 reads each.

| Lines | Bytes | `-O` quiet | `-O` loaded | `-Onone` |
|---|---|---|---|---|
| 3,600 (one hour) | 745,470 | 7.8 ms | 14.9 ms | 12.6 ms |
| 36,000 (ten hours) | 7,526,680 | 80 ms | 150 ms | 126 ms |

Medians. About 2 µs a line, almost all of it `JSONDecoder`.

Decoding only the four fields the summary needs (`app`, `appName`, `idle`, `title`) instead
of a whole `ContextSample` (which also parses the ISO 8601 date):

| Lines | Four fields | Whole sample | |
|---|---|---|---|
| 3,600 | 7.8 ms | 11.5 ms | `-O` quiet |
| 36,000 | 80 ms | 118 ms | `-O` quiet |
| 36,000 | 126 ms | 163 ms | `-Onone` |

Other ways to decode the four fields, decode only (`-O`, loaded run, medians):

| Lines | `JSONDecoder` per line | One `JSONDecoder` call on the lines joined into an array | `JSONSerialization` per line |
|---|---|---|---|
| 3,600 | 14.5 ms | 12.0 ms | 25.6 ms |
| 36,000 | 149 ms | 128 ms | 268 ms |

Joining into one array saves about 15 % but fails whole on a partial last line (a recording
in progress), so the summary decodes line by line and skips a line that does not decode.
A list of many recordings should read their summaries off the main thread.
