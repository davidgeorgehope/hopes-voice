#!/usr/bin/env python3
"""Prints the UDID of the "HV-shared iPhone" simulator, creating it if needed: iOS 26.5 and iPhone 17 Pro like the
behavior gate when this Mac has them (HV_SHARED_RUNTIME / HV_SHARED_DEVICE override), else the newest iOS and iPhone Pro."""
import json, os, subprocess

j = json.loads(subprocess.run(["xcrun", "simctl", "list", "-j"], capture_output=True, text=True).stdout)
ios = sorted([r for r in j["runtimes"] if r.get("isAvailable") and r.get("platform", r["name"].split()[0]) == "iOS"],
             key=lambda r: [int(x) for x in r["version"].split(".")])
ids = [r["identifier"] for r in ios]
rt = os.environ.get("HV_SHARED_RUNTIME") or next((i for i in ids if i.endswith("iOS-26-5")), ids[-1])
for d in j["devices"].get(rt, []):
    if d["name"] == "HV-shared iPhone" and d.get("isAvailable", True):
        print(d["udid"]); raise SystemExit
types = [t["identifier"] for t in j["devicetypes"] if t["name"].startswith("iPhone") and "Pro" in t["name"] and "Max" not in t["name"]]
dev = os.environ.get("HV_SHARED_DEVICE") or next((t for t in types if t.endswith("iPhone-17-Pro")), types[-1])
print(subprocess.run(["xcrun", "simctl", "create", "HV-shared iPhone", dev, rt], capture_output=True, text=True).stdout.strip())
