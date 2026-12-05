#!/usr/bin/env python3
"""trace-timeline.py tp.xml : what each 200 ms of a Time Profiler export was doing (main thread vs others)."""
import sys, collections
import xml.etree.ElementTree as ET
tree = ET.parse(sys.argv[1])
ids = {}
def reg(e):
    if "id" in e.attrib: ids[e.attrib["id"]] = e
    for c in e: reg(c)
reg(tree.getroot())
res = lambda e: ids[e.attrib["ref"]] if "ref" in e.attrib else e
buckets = collections.defaultdict(collections.Counter)
APP = ("BestWishes", "CardStore", "SpeechPlayer", "AssetCache", "ProfileStore", "InstallIdentity", "SyncCoordinator", "ThumbnailCache", "Kokoro", "StarterPack")
for row in tree.getroot().iter("row"):
    k = {c.tag: res(c) for c in row}
    if "tagged-backtrace" not in k or "sample-time" not in k: continue
    th = k["thread"].attrib.get("fmt", "") if "thread" in k else ""
    sec = int(k["sample-time"].text) / 1e9
    names = [res(f).attrib.get("name", "?") for f in k["tagged-backtrace"].findall("frame")]
    if not names: continue
    app = [n for n in names if any(x in n for x in APP)]
    key = ("MAIN " if "Main Thread" in th else "bg   ") + (app[0][:100] if app else names[0][:60])
    buckets[int(sec * 5) / 5][key] += 1
for b in sorted(buckets):
    print(f"{b:5.1f}s", " | ".join(f"{n}:{c}" for n, c in buckets[b].most_common(3)))
