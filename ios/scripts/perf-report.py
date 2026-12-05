#!/usr/bin/env python3
"""perf-report.py speak.log [more logs] : median ms per interaction from PerfTrace lines.
Splits the log into launches at each launch-to-appear; reports the first value of each kind per
launch (the cold one) separately from the median of the later ones."""
import re, sys, statistics as st
burst = "--burst" in sys.argv
sys.argv = [a for a in sys.argv if a != "--burst"]
launches, cur = [], None
for path in sys.argv[1:]:
    for line in open(path, errors="replace"):
        if "perf burst-start" in line and cur is not None:
            cur = {}; launches.append(cur)   # the burst is judged alone, after launch work is over
            continue
        m = re.search(r"perf kind=(\S+) ms=([\d.]+)", line)
        if not m: continue
        kind, ms = m.group(1), float(m.group(2))
        if kind == "launch-to-appear" or cur is None:
            cur = {}; launches.append(cur)
        cur.setdefault(kind, []).append(ms)
kinds = sorted({k for l in launches for k in l})
def med(v): return f"{st.median(v):7.1f}" if v else "      -"
print(f"launches: {len(launches)}")
print(f"{'kind':18} {'first(med)':>10} {'later(med)':>10} {'later(max)':>10}  n")
for k in kinds:
    first = [l[k][0] for l in launches if k in l]
    later = [x for l in launches for x in l.get(k, [])[1:]]
    print(f"{k:18} {med(first)}   {med(later)}   {max(later) if later else 0:9.1f}  {len(first)}+{len(later)}")

if burst:
    # Rapid-burst budget (issue #148): judged on the last launch, which ran with -PerfHangWatch.
    last = launches[-1]
    def p95(v): return sorted(v)[max(0, int(round(0.95 * len(v))) - 1)] if v else 0.0
    taps = last.get("tap", []); hangs = last.get("hang", []); blocks = last.get("block", [])
    print(f"burst: tap settle (includes the next tap when gaps are short) n={len(taps)} p50={st.median(taps) if taps else 0:.1f} p95={p95(taps):.1f} max={max(taps, default=0):.1f} ms")
    print(f"burst: audio p95={p95(last.get('audio', [])):.1f} ms; main-thread blocks >16ms: {len(blocks)} (max {max(blocks, default=0):.0f} ms); hangs >100ms: {len(hangs)} (max {max(hangs, default=0):.0f} ms)")
    bad = []
    if hangs: bad.append(f"{len(hangs)} main-thread hangs over 100 ms")
    if blocks and max(blocks) > 50: bad.append(f"main thread blocked {max(blocks):.0f} ms")
    done = [l for path in sys.argv[1:] for l in open(path, errors="replace") if "perf burst-done" in l]
    if not done: bad.append("burst never finished")
    else:
        m = re.search(r"rounds=(\d+) path=(\d+) strip=(.*)$", done[-1].strip())
        rounds, path, strip = int(m.group(1)), int(m.group(2)), m.group(3)
        want = "|".join(["I", "want", "word 1-1"] * rounds)
        print(f"burst: strip after {rounds} rounds: {strip[:60]}{'...' if len(strip) > 60 else ''}")
        if path != 0: bad.append(f"ended {path} folders deep, not at Home")
        if strip != want: bad.append("strip does not hold the tapped words in order")
    fr = [l for path in sys.argv[1:] for l in open(path, errors="replace") if "perf burst-frames" in l]
    if fr:
        m = re.search(r"seconds=([\d.]+) drawn=(\d+) lost=(\d+) worstgapms=(\d+)", fr[-1])
        secs, drawn, lost, worst = float(m.group(1)), int(m.group(2)), int(m.group(3)), int(m.group(4))
        print(f"burst: frames drawn={drawn} lost={lost} ({100 * lost / max(1, drawn + lost):.1f}% dropped), longest gap {worst} ms")
        if lost / max(1, drawn + lost) > 0.05: bad.append(f"{100 * lost / max(1, drawn + lost):.1f}% of frames dropped")
        if worst > 100: bad.append(f"screen froze for {worst} ms")
    print("BURST BUDGET:", "FAIL - " + "; ".join(bad) if bad else "PASS")
    sys.exit(1 if bad else 0)
