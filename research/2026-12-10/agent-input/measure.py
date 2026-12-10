import json, sys, glob, os, collections
logs = sorted(glob.glob(os.path.join(sys.argv[1], "*.jsonl")))
COMP = 20
tot = collections.Counter(); perapp = {}
thresholds = [5, 10, 20, 30, 60]
rows = []
for path in logs:
    L = []
    for row in open(path, "rb"):
        try: L.append(json.loads(row))
        except Exception: pass
    if not L or "changed" not in L[0] and not any("changed" in l for l in L): 
        tot["logs without changed"] += 1; continue
    ch = [i for i, l in enumerate(L) if (l.get("changed") or 0) >= 160]
    hap = [False] * len(L)
    for k, i in enumerate(ch):
        hap[i] = (k > 0 and i - ch[k-1] <= COMP) or (k + 1 < len(ch) and ch[k+1] - i <= COMP)
    tot["logs"] += 1; tot["frames"] += len(L)
    r = collections.Counter()
    for i, l in enumerate(L):
        if l.get("app") == "com.apple.loginwindow": tot["locked"] += 1; continue
        inp = l["keys"] + l["clicks"] + l["scrolls"] > 0
        idle = l["idle"]
        if inp or idle < 1: tot["touched"] += 1; r["touched"] += 1
        if hap[i]:
            tot["happening"] += 1
            for t in thresholds:
                if idle >= t:
                    tot[f"happening idle>={t}"] += 1; r[t] += 1
                    perapp.setdefault(t, collections.Counter())[l.get("appName") or "?"] += 1
        elif idle >= 120: tot["quiet idle>=120"] += 1
        elif idle >= 1: tot["quiet idle 1-120"] += 1
    rows.append((os.path.basename(path)[:19], len(L), r["touched"], r[10], r[30], r[60]))
for k in sorted(tot): print(f"{k:28} {tot[k]}")
print("\nper recording: frames touched hands-off>=10 >=30 >=60")
for r in rows:
    if r[1] >= 60: print("  %-20s %6d %6d %6d %6d %6d" % r)
for t in (10, 30):
    print(f"\napps in front while happening, idle>={t}:", perapp.get(t, collections.Counter()).most_common(8))
