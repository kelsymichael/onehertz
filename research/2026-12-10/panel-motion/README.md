# Panel motion: what a smooth sidebar does (2026-12-10)

The maintainer recorded another app's sidebar opening and closing (60 fps, 3.7 s, six
toggles, two of them pressed while the last was still moving) as the motion to match. The
recording is not kept here. Measured from it, frame by frame, by the position of the
content's centred mark on one pixel row:

| ms after the press | 17 | 33 | 50 | 67 | 83 | 100 | 117 | 133 | 150 | 183 | 250 | 300 | 367 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| share of the way | 0.34 | 0.47 | 0.59 | 0.68 | 0.74 | 0.79 | 0.84 | 0.88 | 0.90 | 0.93 | 0.975 | 0.99 | 1.00 |

- No ease-in: the first frame after the press is already a third of the way. From there
  it slows all the way, close to an exponential with a time constant of about 65 ms.
- Opening and closing follow the same curve.
- The sidebar slides at its full width past the window's edge (its contents stay fixed to
  its moving edge; nothing is squeezed or re-wrapped), and the content beside it takes
  the room in the same frames, re-centring every frame.
- A press on the way turns it round from where it is, in the next frame, on the same curve.

A cubic Bézier of (0.16, 1, 0.3, 1) over 0.40 to 0.45 s gives 0.58 at 50 ms, 0.82 at
100 ms and 0.93 at 150 ms, within 0.03 of the table. `Motion.column` is that curve over
0.42 s.

## The app's own motion

A dev build with `Motion.column`, its window 998 pt wide with both panels open, recorded
from the screen at 60 fps while a screen-control tool pressed the Sidebar button four times
and the Inspector button twice. The sidebar's slide was read from one pixel row (its
contents against the first frame's, shifted), which is rough past 0.8 of the way.

| ms after the first moving frame | 0 | 17 | 33 | 67 |
|---|---|---|---|---|
| closing, share of the way | 0.05 | 0.32 | 0.53 | 0.70 |

| ms into the opening | 0 | 17 | 33 | 50 | 67 | 83 | 100 | 117 | 133 | 150 | 167 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| share still to go | 0.47 | 0.34 | 0.28 | 0.19 | 0.15 | 0.11 | 0.09 | 0.07 | 0.04 | 0.04 | 0 |

- The opening has a new position in every 60 fps frame: none was repeated.
- A frame from the middle shows the sidebar cut by the window's edge at its full width,
  the clips laid out for the width of that frame, and the strip part faded.

## Not seen

A press during the motion (the tool's presses came about 0.5 s apart, after each had
settled), the menu-bar panel (it has no columns), and Reduce Motion on.

## Two faults seen in the build, and what stopped them

- The strip that takes the sidebar's place only faded at first. A view that arrives is laid
  out where it will end, so it stood at the window's left edge over the sidebar still
  sliding out. With an offset of the sidebar's width in its transition it stays on the
  centre column's moving edge (six frames of four quick presses: no overlap either way).
- The views inside the arriving sidebar each took part in the move, and a button's words
  stood apart from the button. A `transaction` with no animation on the insides stopped
  that and the slide with it (the sidebar was revealed in place). A `geometryGroup` on each
  sliding part keeps the slide and moves the part whole (three frames each way).
