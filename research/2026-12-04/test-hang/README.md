# The test run that never ended

2026-12-04. On the CI machine (eight-core M1) a `swift test` run sometimes never finished:
the check ran into its 15-minute limit. This is the record of what it was.

## What a hung run looks like

- The test process is alive and idle: 0 % CPU, every thread parked. A `sample` shows the
  main thread in `CFRunLoopRun` and no test code on any stack.
- One `AVAssetWriter` pipeline is still alive in the process.
- The list of tests "started but not passed" in the run's output is not evidence:
  `swift test` buffers its output, and a killed run loses the tail. Two wrong guesses
  below came from reading that list.

## Runs

Each row is the same loop on the CI machine: build once, then `swift test --skip-build`
again and again, stopping at the first run that sits idle (then `sample` it).

| Source | Clean runs before a hang |
|---|---|
| The branch under review | 2 |
| The same, tests keeping their abandoned writers alive | 3 |
| The same, with trace lines printed to standard output | 1 (the trace's tail was lost) |
| The same, the unclosed-master fixture a settled copy | 3 |
| Version 0.6.0 as released (control) | 12 |
| The branch, tracing each `await` to a file with `write(2)` | 5 |
| The branch with `Feed.append` (the fix) | 40, stopped there with no hang |

So the hang is not from that day's changes: 0.6.0 does it too, about one run in ten.

## The trace

Every `await` in `ShareExporter`, `Retimer`, `Thumbnail` and the test fixtures wrote a
line (time, file, line number, a per-call id, the source text) straight to a file before
it ran. In the run that hung, the last line of each of the 15 share exports was:

| Last line written | Exports |
|---|---|
| `await writer.finishWriting()` (the last step) | 13 |
| `try await asset.loadTracks…` (the export a test expects to fail; not checked further) | 1 |
| `try await receiver.append(frame, with: …)` | 1 |

That one export entered `append` at 1796424579.86. Other tests went on for another 16
seconds, the trace ends at 1796424596.04, and the process was idle from then on. The
append never returned and never threw.

`append` is `AVAssetWriterInput.PixelBufferReceiver.append(_:with:)`, the macOS 27 call
that waits until the input is ready for more data and then appends.

## Two wrong guesses

1. Writers that tests abandon without finishing, torn down while others run. Keeping
   them alive changed nothing.
2. Readers on a master that is still being written. Making the fixture a settled copy
   changed nothing about the hang. It stays, because it fixed a different failure (a
   recovery test that saw the master's bytes change under it).

The control on 0.6.0 should have been the first run, not the sixth.

## The fix

`Feed.append` asks the receiver with `appendImmediately`, which returns at once and says
whether the frame was taken, every 2 ms. It stops when the writer is no longer writing or
when no frame has been taken for 30 s, and the copy then fails with the writer's state in
its message. `ShareExporter` and `Retimer` use it; neither awaits the receiver's `append`.

With the fix the same loop ran 40 times in a row, 44 to 51 s each, with no hang, no
failed test and no stall reported in any run's output. Against one hang in about ten
runs before, 40 clean runs is strong but not proof.

## Not known

- Whether the writer had really stopped taking frames or the waiting call missed its
  wake-up. With the fix, a real stall shows as a failed copy that says so.
- Whether a copy seen stuck at 85 % in the app that morning was this.
- `writer.finishWriting()` and the reader's `next()` are still open-ended waits. Neither
  was seen to hang.
