# Pausing one recording (2026-12-09)

Question: can a recording be paused and go on in the same master, and what does the pause
do to the master's timeline?

## What was run

`spike/` is a throwaway command built in the scratchpad against `OneHertzCore`. It opens a
capture stream as the recorder does (main display, 5120 x 2880, `xf44`, HEVC Main 4:4:4 10),
writes 8 frames one second apart through `MasterWriter`, stops the stream, waits, opens a
new stream, writes 8 more frames at the next whole seconds into the same writer, closes the
movie and reads the samples back. It creates only new files.

| Run | Pause | Log |
|---|---|---|
| 20 s pause | 20 s | `run-20s.log` |
| killed in mid-pause (`SIGKILL` 10 s into the pause), then read back | 20 s | `run-kill.log` |
| 150 s pause, run alone | 150 s | `run-150s.log` |

The first two ran at the same time, one second apart.

## What was seen

- One master takes frames from two capture streams. All three movies read back whole:
  16 frames, 16.0 s, every frame exactly 1.0 s after the one before, one keyframe. The
  encoder is not disturbed by 150 s without a frame.
- Stopping the stream took 0.04 to 0.11 s. A new stream delivered its first frame 0.03 to
  0.24 s after it was asked for (the first stream of a process: 0.7 to 0.8 s).
- While paused nothing is captured: the stopped stream delivered no further frame, and the
  file did not grow.
- Killed in mid-pause, the master kept 6 of the 8 frames written before the pause: what the
  last fragment held. That is the ordinary cost of a kill (`fragmentSeconds`), paid for
  the seconds before the pause. Nothing flushes a fragment early.
- In the 20 s run the stopped stream later called `didStopWithError` ("application
  connection being interrupted"). It did not in the 150 s run, made alone. The other
  process was killed during that run's pause, which may be the cause; that was not
  established. Either way a stream the recorder stopped itself must not count as an
  interruption.

## What was built on it

`ScreenRecorder.pause()` stops the capture stream and keeps the movie open;
`resume()` starts a new stream. The master holds no gap: `TickTimeline` puts the first
frame after a pause one second after the last one before it, as the timeline already
behaves across a sleep (the host clock does not advance asleep). A pause is visible in
`context.jsonl`, where `wall` jumps between two frames one second apart on the timeline.

Checked live through the product code: `hz record --seconds 24 --pause-at 6 --pause-for 8`
gave 18 frames, spacing 1.0 to 1.02 s, no interruption reported, and `wall` jumping 8.7 s
between frames 6 and 7.

## Not checked

- A pause of hours.
- A display unplugged or changed in size while paused. `resume()` refuses a stream of
  another size; that path was not exercised.
- Sleep during a pause.
