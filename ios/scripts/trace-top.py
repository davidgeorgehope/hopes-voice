#!/usr/bin/env python3
"""trace-top.py tp.xml [t0 t1] [thread-substring] : top inclusive and self frames of a Time Profiler export
(xctrace export --xpath '/trace-toc/run[1]/data/table[@schema="time-profile"]'). Times in seconds from trace start."""
import re, sys, collections
import xml.etree.ElementTree as ET
path = sys.argv[1]
t0 = float(sys.argv[2]) if len(sys.argv) > 2 else 0
t1 = float(sys.argv[3]) if len(sys.argv) > 3 else 1e9
want = sys.argv[4] if len(sys.argv) > 4 else "Main Thread"
tree = ET.parse(path)
ids = {}
def reg(e):
    if "id" in e.attrib: ids[e.attrib["id"]] = e
    for c in e: reg(c)
reg(tree.getroot())
def res(e):
    return ids[e.attrib["ref"]] if "ref" in e.attrib else e
incl, selfc = collections.Counter(), collections.Counter()
total = 0
for row in tree.getroot().iter("row"):
    kids = {c.tag: res(c) for c in row}
    t = kids.get("sample-time"); th = kids.get("thread"); w = kids.get("weight"); bt = kids.get("tagged-backtrace")
    if t is None or th is None or bt is None: continue
    sec = int(t.text) / 1e9
    if not (t0 <= sec <= t1): continue
    if want not in th.attrib.get("fmt", ""): continue
    ms = int(w.text) / 1e6 if w is not None else 1.0
    names = []
    for f in bt.findall("frame"):
        f = res(f)
        names.append(f.attrib.get("name", "?"))
    if not names: continue
    total += ms
    selfc[names[0]] += ms
    for n in set(names): incl[n] += ms
print(f"samples window {t0}-{t1}s thread~{want}: total {total:.0f} ms")
print("--- inclusive")
import os
needle = os.environ.get("TOP_FILTER")
for n, v in [kv for kv in incl.most_common() if not needle or re.search(needle, kv[0])][:int(os.environ.get("TOP_N", "45"))]: print(f"{v:8.0f}  {n[:140]}")
print("--- self")
for n, v in selfc.most_common(20): print(f"{v:8.0f}  {n[:140]}")
