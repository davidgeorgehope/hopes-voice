#!/usr/bin/env python3
"""landscape-layout-gate: Hope's Voice landscape layout gate.

Before a landscape layout fix counts as done, this screenshots every folder of the
board on every target simulator, in landscape:
  iphone17      iPhone 17
  promax        iPhone 16 Pro Max
  ipad          iPad (A16)
  duo-folded    iPhone Duo, folded (outer screen)
  duo-unfolded  iPhone Duo, unfolded (inner screen)
and fails if any folder's buttons are off screen or a folder shows as an empty
black screen (the #213 bug David hit after PR #215: "I want" in landscape showed
only its empty top rows).

How: builds the app and LandscapeLayoutGateUITests once (derived data on
/Volumes/<ExternalDrive>/), then for each target uses a dedicated simulator named
landscape-gate-<target>, runs the UI test (which opens every folder and saves a
screenshot plus the button frames), and judges the capture with
landscape-layout-check.py. On the Duo the UI test cannot rotate the screen, so the
gate drives it with simctl + axe (hinge, rotate, launch, screenshot, describe-ui).

usage:
  landscape-layout-gate.py [--repo DIR] [--board JSON] [--out DIR] [--targets a,b]
                           [--skip-build] [--portrait]
  landscape-layout-gate.py --check-only CAPTURE_DIR --board JSON   (judge a capture)

Exit codes:
  0  every folder passes on every target
  2  usage / build / simulator / tool error, or a capture did not finish
  3  layout failure on at least one target
  4  a required target simulator is missing or could not be prepared
"""
from __future__ import annotations

import argparse
import datetime
import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
CHECK = HERE / "landscape-layout-check.py"
BID = "com.davidgeorgehope.hopesvoice"
# The family board is private and lives outside the repo; name it with --board or
# HV_LANDSCAPE_GATE_BOARD. Never commit it or its screenshots.
DEFAULT_BOARD = os.environ.get("HV_LANDSCAPE_GATE_BOARD", "")
WORK_ROOT = Path("/Volumes/Work/aac-landscape-gate")

TARGETS = {
    # name: (simulator name, device type name, runtime hint, duo posture)
    "iphone17": ("landscape-gate-iphone17", "iPhone 17", None, None),
    "promax": ("landscape-gate-promax", "iPhone 16 Pro Max", None, None),
    "ipad": ("landscape-gate-ipad", "iPad (A16)", None, None),
    "duo-folded": ("landscape-gate-duo", "iPhone Duo", "Duo", "closed"),
    "duo-unfolded": ("landscape-gate-duo", "iPhone Duo", "Duo", "open"),
}


def log(msg: str) -> None:
    print(f"landscape-layout-gate: {msg}", flush=True)


def run(cmd: list[str], **kw) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def simctl(*args: str) -> subprocess.CompletedProcess:
    return run(["xcrun", "simctl", *args])


def find_or_create_sim(name: str, type_name: str, runtime_hint: str | None) -> str | None:
    data = json.loads(simctl("list", "devices", "available", "-j").stdout)
    for runtime, devices in data["devices"].items():
        for d in devices:
            if d["name"] == name:
                return d["udid"]
    types = json.loads(simctl("list", "devicetypes", "-j").stdout)["devicetypes"]
    dtype = next((t["identifier"] for t in types if t["name"] == type_name), None)
    if not dtype:
        return None
    runtimes = [r for r in json.loads(simctl("list", "runtimes", "-j").stdout)["runtimes"]
                if r.get("isAvailable") and "iOS" in r["name"]]
    if runtime_hint:
        runtimes = [r for r in runtimes if runtime_hint in r["identifier"]] or runtimes
    else:
        runtimes = [r for r in runtimes if "Duo" not in r["identifier"]] or runtimes
    runtimes.sort(key=lambda r: [int(x) for x in r["version"].split(".")])
    for rt in reversed(runtimes):
        created = simctl("create", name, dtype, rt["identifier"])
        if created.returncode == 0:
            return created.stdout.strip()
    return None


def boot(udid: str) -> bool:
    simctl("boot", udid)
    return simctl("bootstatus", udid, "-b").returncode == 0


def build(repo: Path, dd: Path, udid: str) -> bool:
    vendor = repo / "ios" / "BestWishes" / "Vendor" / "onnxruntime.xcframework"
    if not vendor.exists():
        run(["sh", str(repo / "ios" / "scripts" / "fetch-onnxruntime.sh")])
    dd.mkdir(parents=True, exist_ok=True)
    logf = dd.parent / "build.log"
    with logf.open("w") as fh:
        rc = subprocess.run(
            ["xcodebuild", "build-for-testing", "-project", "ios/BestWishes/BestWishes.xcodeproj",
             "-scheme", "BestWishes", "-destination", f"platform=iOS Simulator,id={udid}",
             "-derivedDataPath", str(dd)],
            cwd=repo, stdout=fh, stderr=subprocess.STDOUT).returncode
    if rc != 0:
        log(f"build failed (see {logf})")
    return rc == 0


def capture_uitest(repo: Path, dd: Path, udid: str, board: Path, out: Path, portrait: bool) -> bool:
    env = dict(os.environ, TEST_RUNNER_HV_LANDSCAPE_GATE="1", TEST_RUNNER_HV_GATE_BOARD=str(board),
               TEST_RUNNER_HV_GATE_OUT=str(out), TEST_RUNNER_HV_GATE_PORTRAIT="1" if portrait else "0")
    simctl("uninstall", udid, BID)
    with (out.parent / f"{out.name}.log").open("w") as fh:
        subprocess.run(
            ["xcodebuild", "test-without-building", "-parallel-testing-enabled", "NO",
             "-project", "ios/BestWishes/BestWishes.xcodeproj", "-scheme", "BestWishes",
             "-destination", f"platform=iOS Simulator,id={udid}", "-derivedDataPath", str(dd),
             "-only-testing:BestWishesUITests/LandscapeLayoutGateUITests"],
            cwd=repo, env=env, stdout=fh, stderr=subprocess.STDOUT)
    return (out / "done.json").exists()


def axe_bin() -> str | None:
    found = shutil.which("axe")
    if found:
        return found
    for candidate in ("/opt/homebrew/bin/axe", "/usr/local/bin/axe"):
        if Path(candidate).exists():
            return candidate
    return None


def axe(*args: str) -> subprocess.CompletedProcess:
    return run([axe_bin() or "axe", *args])


def ax_tree(udid: str) -> list | None:
    for _ in range(4):
        p = axe("describe-ui", "--udid", udid)
        if p.returncode == 0 and p.stdout.strip():
            try:
                return json.loads(p.stdout)
            except ValueError:
                pass
        time.sleep(3)
    return None


def walk(nodes):
    for n in nodes:
        yield n
        yield from walk(n.get("children") or [])


def dump_from_tree(tree: list, folder: str, orientation: str, png_name: str) -> dict:
    def conv(f):
        return {"x": f["x"], "y": f["y"], "w": f["width"], "h": f["height"]}

    window = tree[0]["frame"] if tree else {"x": 0, "y": 0, "width": 0, "height": 0}
    board = None
    cells: dict[str, dict] = {}
    title = ""
    for n in walk(tree):
        uid = n.get("AXUniqueId") or ""
        f = n.get("frame") or {}
        if uid == "boardScroll" and board is None:
            board = f
        if uid == "currentFolderName":
            title = n.get("AXLabel") or ""
        if uid.startswith(("card-", "folder-")) and f.get("width", 0) > 0 and f.get("height", 0) > 0:
            r = conv(f)
            if uid in cells:
                o = cells[uid]
                x0, y0 = min(o["x"], r["x"]), min(o["y"], r["y"])
                x1 = max(o["x"] + o["w"], r["x"] + r["w"])
                y1 = max(o["y"] + o["h"], r["y"] + r["h"])
                cells[uid] = {"x": x0, "y": y0, "w": x1 - x0, "h": y1 - y0}
            else:
                cells[uid] = r
    return {"folder": folder, "orientation": orientation, "title": title, "window": conv(window),
            "board": conv(board) if board else None,
            "cells": [{"id": k, "frame": v} for k, v in cells.items()], "screenshot": png_name}


def importing(tree: list) -> bool:
    return any((n.get("AXLabel") or "").startswith("Adding pictures") for n in walk(tree))


def wait_settled(udid: str, timeout: float = 240) -> list | None:
    deadline = time.time() + timeout
    tree = None
    while time.time() < deadline:
        tree = ax_tree(udid)
        if tree and any((n.get("AXUniqueId") or "") == "boardScroll" for n in walk(tree)) and not importing(tree):
            time.sleep(2)
            return ax_tree(udid) or tree
        time.sleep(2)
    return tree


def active_orientation(udid: str) -> str:
    for line in axe("displays", "--udid", udid).stdout.splitlines():
        if line.strip().startswith("Active"):
            return line
    return ""


def duo_turn_to(udid: str, want: str) -> bool:
    for _ in range(5):
        if want in active_orientation(udid):
            return True
        axe("rotate", "left", "--udid", udid)
        time.sleep(1.5)
    return want in active_orientation(udid)


def folder_ids(board: Path) -> list[str]:
    doc = json.loads(board.read_text())
    ids = {b["id"] for b in doc["boards"]}
    targets: list[str] = []
    for b in doc["boards"]:
        for c in b.get("cells", []):
            if c.get("type") == "folder" and c.get("target") in ids and c["target"] not in targets:
                targets.append(c["target"])
    home = doc.get("profile", {}).get("homeBoard", "home")
    return [home] + sorted(t for t in targets if t != home)


def safe_name(fid: str) -> str:
    return "".join(c if (c.isalnum() or c in "-_") else "_" for c in fid)


def capture_duo(app: Path, udid: str, posture: str, board: Path, out: Path, portrait: bool) -> bool:
    simctl("terminate", udid, BID)
    if simctl("install", udid, str(app)).returncode != 0:
        log("duo: install failed")
        return False
    if axe("hinge", "set", posture, "--udid", udid).returncode != 0:
        time.sleep(3)
        if axe("hinge", "set", posture, "--udid", udid).returncode != 0:
            log(f"duo: could not set hinge to {posture}")
            return False
    time.sleep(2)
    simctl("launch", "--terminate-running-process", udid, BID, "-ClearImportedBoard")
    time.sleep(3)
    simctl("launch", "--terminate-running-process", udid, BID, "-KidMode", "-ImportBoard", str(board))
    wait_settled(udid)
    folders = folder_ids(board)
    (out / "folders.json").write_text(json.dumps({"folders": folders}))
    orientations = ["landscape"] + (["portrait"] if portrait else [])
    for orientation in orientations:
        for fid in folders:
            axe("hinge", "set", posture, "--udid", udid)
            simctl("launch", "--terminate-running-process", udid, BID, "-KidMode", "-OpenFolder", fid)
            wait_settled(udid, 60)
            duo_turn_to(udid, orientation)
            time.sleep(1.5)
            tree = wait_settled(udid, 30) or []
            base = f"{orientation}--{safe_name(fid)}"
            axe("screenshot", "--udid", udid, "--output", str(out / f"{base}.png"))
            (out / f"{base}.json").write_text(json.dumps(dump_from_tree(tree, fid, orientation, base + ".png")))
    simctl("terminate", udid, BID)
    (out / "done.json").write_text(json.dumps({"done": True, "folders": len(folders)}))
    return True


def judge(cap: Path, board: Path, label: str, orientation: str = "landscape") -> int:
    p = run([sys.executable, str(CHECK), str(cap), "--board", str(board), "--label", label,
             "--orientation", orientation, "--json", str(cap / f"check-{orientation}.json")])
    sys.stdout.write(p.stdout)
    sys.stderr.write(p.stderr)
    return p.returncode


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Hope's Voice landscape layout gate.")
    ap.add_argument("--repo", default=os.getcwd(), help="Hope's Voice checkout (default: current directory)")
    ap.add_argument("--board", default=DEFAULT_BOARD, help="board JSON to import (or set HV_LANDSCAPE_GATE_BOARD)")
    ap.add_argument("--out", help="output directory (default: /Volumes/Work/aac-landscape-gate/runs/<time>)")
    ap.add_argument("--targets", default=",".join(TARGETS), help="comma list of " + ", ".join(TARGETS))
    ap.add_argument("--skip-build", action="store_true", help="reuse the existing build in the derived data dir")
    ap.add_argument("--portrait", action="store_true", help="also capture and judge portrait")
    ap.add_argument("--check-only", help="judge an existing capture directory and exit")
    ap.add_argument("--label", default="")
    a = ap.parse_args(argv)

    if not a.board:
        log("no board given: pass --board JSON or set HV_LANDSCAPE_GATE_BOARD")
        return 2
    board = Path(a.board).expanduser().resolve()
    if not board.is_file():
        log(f"board not found: {board}")
        return 2
    if a.check_only:
        return judge(Path(a.check_only), board, a.label or Path(a.check_only).name)
    if sys.platform != "darwin" or not shutil.which("xcrun"):
        log("must run on the Mac mini (needs Xcode simulators)")
        return 2
    if not WORK_ROOT.parent.is_dir():
        log(f"{WORK_ROOT.parent} is not mounted; heavy builds must stay on the external drive")
        return 2
    targets = [t.strip() for t in a.targets.split(",") if t.strip()]
    unknown = [t for t in targets if t not in TARGETS]
    if unknown:
        log(f"unknown targets: {unknown}")
        return 2
    repo = Path(a.repo).resolve()
    out = Path(a.out) if a.out else WORK_ROOT / "runs" / datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    out.mkdir(parents=True, exist_ok=True)
    dd = WORK_ROOT / "dd"
    head = run(["git", "-C", str(repo), "rev-parse", "--short", "HEAD"]).stdout.strip()
    dirty = run(["git", "-C", str(repo), "status", "--porcelain"]).stdout.strip()
    log(f"repo {repo} @ {head}{' (uncommitted changes)' if dirty else ''}; output {out}")

    sims: dict[str, str] = {}
    for t in targets:
        name, dtype, hint, _ = TARGETS[t]
        if name in sims:
            continue
        udid = find_or_create_sim(name, dtype, hint)
        if not udid:
            log(f"{t}: no simulator for {dtype}")
            return 4
        sims[name] = udid

    first = sims[TARGETS[targets[0]][0]]
    if not boot(first):
        log("could not boot simulator")
        return 4
    if not a.skip_build and not build(repo, dd, first):
        return 2
    app = dd / "Build" / "Products" / "Debug-iphonesimulator" / "BestWishes.app"
    if not app.is_dir():
        log(f"app not built: {app}")
        return 2

    summary = {"repo": str(repo), "commit": head, "dirty": bool(dirty), "board": board.name, "targets": {}}
    worst = 0
    for t in targets:
        name, _, _, posture = TARGETS[t]
        udid = sims[name]
        cap = out / t
        shutil.rmtree(cap, ignore_errors=True)
        cap.mkdir(parents=True)
        if not boot(udid):
            log(f"{t}: could not boot {name}")
            summary["targets"][t] = {"exit": 4}
            worst = max(worst, 4)
            continue
        started = time.time()
        if posture:
            if not axe_bin():
                log("axe is required for the Duo targets")
                return 2
            ok = capture_duo(app, udid, posture, board, cap, a.portrait)
        else:
            ok = capture_uitest(repo, dd, udid, board, cap, a.portrait)
        if not ok:
            log(f"{t}: capture did not finish")
            summary["targets"][t] = {"exit": 2}
            worst = max(worst, 2)
            continue
        rc = judge(cap, board, t)
        if a.portrait and rc in (0, 3):
            rc = max(rc, judge(cap, board, t + " portrait", "portrait"))
        summary["targets"][t] = {"exit": rc, "seconds": round(time.time() - started)}
        if rc == 2:
            worst = max(worst, 2)
        elif rc != 0 and worst != 2:
            worst = 3
    summary["exit"] = worst
    (out / "summary.json").write_text(json.dumps(summary, indent=1))
    log("PASS" if worst == 0 else f"FAIL (exit {worst})")
    for t, r in summary["targets"].items():
        log(f"  {t}: exit {r['exit']}")
    return worst


if __name__ == "__main__":
    sys.exit(main())
