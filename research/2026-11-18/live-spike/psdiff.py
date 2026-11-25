"""Diff two `ps -Aceo pid,time,comm` snapshots; print CPU-seconds used per process in between."""
import sys


def load(path):
    out = {}
    for line in open(path).read().splitlines()[1:]:
        parts = line.split(None, 2)
        if len(parts) < 3:
            continue
        pid, t, comm = parts
        secs = 0.0
        for piece in t.split(":"):
            secs = secs * 60 + float(piece)
        out[pid] = (secs, comm)
    return out


before, after, wall = load(sys.argv[1]), load(sys.argv[2]), float(sys.argv[3])
names = ("WindowServer", "replayd", "screencaptureui", "ScreenCaptureKit", "VTEncoderXPCService", "VTDecoderXPCService", "spike2", "SCK", "ControlCenter")
rows = []
for pid, (secs, comm) in after.items():
    delta = secs - before.get(pid, (0.0, comm))[0]
    rows.append((delta, comm))
rows.sort(reverse=True)
print(f"watched processes over {wall:.0f}s:")
for delta, comm in rows:
    if any(n.lower() in comm.lower() for n in names):
        print(f"  {comm:28s} {delta:6.2f} CPU-s  = {delta / wall * 100:5.1f}% of one core")
print("top 6 overall:", ", ".join(f"{c} {d:.1f}s" for d, c in rows[:6]))
