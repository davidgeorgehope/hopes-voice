#!/usr/bin/env python3
"""first-tap-check.py speak.log : judge the first tap after a cold launch (issue #146).
Reads the log FirstTapColdUITests leaves (run it with PERF_TEST=FirstTapColdUITests ios/scripts/perf-sim.sh).
Per launch it takes the first `audio` value (tap to sound starting) and the first `tap` value (tap to
screen settled). Fails if the median first audio is slow, or more than MAX_GAP ms behind the later taps,
or any single launch is far off. A build with no launch warm-up measures about 110 ms here (iPad sim); the
warmed build about 27 ms. On an iPhone sim the first "I" (device voice) took 51 ms until the shared synthesizer was warmed too, 14 ms after."""
import re, statistics as st, sys

MAX_FIRST_AUDIO, MAX_GAP, MAX_ANY = 40.0, 25.0, 90.0
launches, cur = [], None
for line in open(sys.argv[1], errors="replace"):
    m = re.search(r"perf kind=(\S+) ms=([\d.]+)", line)
    if not m:
        continue
    kind, ms = m.group(1), float(m.group(2))
    if kind == "launch-to-appear":
        cur = {}
        launches.append(cur)
    elif cur is not None:
        cur.setdefault(kind, []).append(ms)
firsts = [l["audio"][0] for l in launches if l.get("audio")]
laters = [x for l in launches for x in l.get("audio", [])[1:]]
taps = [l["tap"][0] for l in launches if l.get("tap")]
if not firsts or not laters:
    print("FIRST TAP BUDGET: FAIL - no audio timings in the log")
    sys.exit(1)
first, later = st.median(firsts), st.median(laters)
print(f"launches={len(launches)} first audio median={first:.1f} ms (max {max(firsts):.1f}), later audio median={later:.1f} ms, "
      f"first tap settle median={st.median(taps) if taps else 0:.1f} ms")
bad = []
if first > MAX_FIRST_AUDIO: bad.append(f"first audio {first:.0f} ms is over {MAX_FIRST_AUDIO:.0f}")
if first - later > MAX_GAP: bad.append(f"first audio is {first - later:.0f} ms behind later taps (limit {MAX_GAP:.0f})")
if max(firsts) > MAX_ANY: bad.append(f"one launch took {max(firsts):.0f} ms to the first sound (limit {MAX_ANY:.0f})")
print("FIRST TAP BUDGET:", "FAIL - " + "; ".join(bad) if bad else "PASS")
sys.exit(1 if bad else 0)
