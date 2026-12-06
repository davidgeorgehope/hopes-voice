#!/usr/bin/env python3
"""Times the Android app with the iOS speed gate's scenarios and math, for side-by-side reports.

  android/scripts/perf-android.py [--passes 3] [--label tablet] [--out DIR] [--no-build]

Builds the perf APK (release code, debug-signed, test hooks on; see diag/LaunchHooks.kt), installs it on the attached
emulator or device (ANDROID_SERIAL picks one), runs every scenario in ios/perf/baseline.json the way the iOS UI tests
drive the simulator (adb taps instead of XCUITest), pulls the app's speak log, and measures it with
ios/scripts/perf-gate.py's own measure() so both platforms use one definition of each metric. Prints the medians next to
the iOS baseline and appends every pass to DIR/results.tsv.

Not a gate. Emulator and simulator numbers are not directly comparable: different hosts, GPUs, frame pipelines, and
UI drivers. Use this to compare Android with itself over time and to spot order-of-magnitude gaps.
"""
import argparse, datetime, importlib.util, json, os, re, statistics as st, subprocess, sys, time
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
PKG = "com.davidgeorgehope.hopesvoice"
FILES = f"/sdcard/Android/data/{PKG}/files"
BOARD_DIR = os.path.expanduser(os.environ.get("PERF_BOARD_DIR", "~/workspace/aac-tools/perfboard"))
OFFLINE = ["--es", "API_BASE_URL", "http://127.0.0.1:9"]  # like the iOS default install: nothing to fetch

spec = importlib.util.spec_from_file_location("perf_gate", os.path.join(REPO, "ios", "scripts", "perf-gate.py"))
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)
ADB = [os.path.join(os.environ.get("ANDROID_HOME", ""), "platform-tools", "adb")]
if not os.path.exists(ADB[0]):
    ADB = ["adb"]


def adb(*args, check=False):
    r = subprocess.run(ADB + list(args), capture_output=True, text=True)
    if check and r.returncode:
        raise RuntimeError(f"adb {' '.join(args)}: {r.stderr.strip()}")
    return r.stdout


def nodes():
    """On-screen board tiles and controls from a UI Automator dump, in screen order."""
    adb("shell", "uiautomator", "dump", "/sdcard/hv-perf-ui.xml")
    xml = adb("exec-out", "cat", "/sdcard/hv-perf-ui.xml")
    out = []
    try:
        root = ET.fromstring(xml[xml.find("<"):])
    except ET.ParseError:
        return out
    for n in root.iter("node"):
        desc, text = n.get("content-desc", ""), n.get("text", "")
        m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", n.get("bounds", ""))
        if not m:
            continue
        x1, y1, x2, y2 = map(int, m.groups())
        if y2 - y1 < 40 or x2 - x1 < 40:
            continue
        kind = "word" if desc.startswith("Word ") else "folder" if desc.startswith("Folder ") else None
        out.append({"kind": kind, "name": desc or text, "x": (x1 + x2) // 2, "y": (y1 + y2) // 2})
    return out


def find(ns, kind=None, name=None):
    return [n for n in ns if (kind is None or n["kind"] == kind) and (name is None or n["name"] == name)]


def tap(n):
    adb("shell", "input", "tap", str(n["x"]), str(n["y"]))


def launch(extra):
    adb("shell", "am", "start", "-W", "-S", "-n", f"{PKG}/.MainActivity", *OFFLINE, "--ez", "PerfTrace", "true", *extra)


def wait_board(timeout=40):
    end = time.time() + timeout
    while time.time() < end:
        ns = nodes()
        if find(ns, "word") or find(ns, "folder"):
            return ns
        time.sleep(0.3)
    raise RuntimeError("board did not appear")


def alive():
    return bool(adb("shell", "pidof", PKG).strip())


def fresh(scenario):
    adb("shell", "pm", "clear", PKG)
    adb("shell", "mkdir", "-p", FILES)
    if scenario == "large":
        adb("push", BOARD_DIR, f"{FILES}/perfboard", check=True)
        launch(["--es", "ImportBoard", "perfboard/perf.bestwishes.json"])
        time.sleep(20)  # the import finishes, as in PerfDriveUITests
        adb("shell", "am", "force-stop", PKG)
    adb("shell", "rm", "-f", f"{FILES}/speak.log")


def drive(rounds):
    """PerfDriveUITests.testFirstTapsAndNavigation."""
    w, h = screen()
    for _ in range(rounds):
        launch([])
        wait_board()
        time.sleep(2.0)
        ns = nodes()
        for word in find(ns, "word")[:4]:
            tap(word)
            time.sleep(1.5)
        for speak in find(ns, name="Speak")[:1]:
            tap(speak)
        time.sleep(3.0)
        for _ in range(2):
            folders = find(nodes(), "folder")
            if not folders:
                break
            tap(folders[0])
            time.sleep(1.5)
            inside = nodes()
            if find(inside, "word"):
                tap(find(inside, "word")[0])
            time.sleep(1.5)
            back = find(inside, name="Back") or find(inside, name="Home")
            if back:
                tap(back[0])
            time.sleep(1.5)
        adb("shell", "input", "swipe", str(w // 2), str(h * 3 // 4), str(w // 2), str(h // 4), "80")
        time.sleep(1.0)
        adb("shell", "input", "swipe", str(w // 2), str(h // 4), str(w // 2), str(h * 3 // 4), "80")
        time.sleep(1.0)
        if not alive():
            return 1
    return 0


def cold(rounds):
    """FirstTapColdUITests: first word, second word, first again, as soon as the board exists."""
    for _ in range(rounds):
        launch([])
        words = find(wait_board(), "word")
        for i in (0, 1, 0):
            if len(words) > i:
                tap(words[i])
            time.sleep(3)
        if not alive():
            return 1
    return 0


def burst(rounds):
    """BurstTapUITests: the app drives the burst itself (BurstDriver), with the main-thread block watch on."""
    launch(["--ez", "PerfHangWatch", "true", "--ei", "PerfBurst", str(rounds)])
    time.sleep(3 + rounds * 2.2 + 6)
    return 0 if alive() else 1


def screen():
    m = re.search(r"(\d+)x(\d+)", adb("shell", "wm", "size"))
    return (int(m.group(1)), int(m.group(2))) if m else (1080, 1920)


def one_pass(label, out):
    vals = {}
    for name, test, scen, rounds, _ in gate.RUNS:
        fresh(scen)
        rc = {"PerfDriveUITests": drive, "FirstTapColdUITests": cold, "BurstTapUITests": burst}[test](rounds)
        log = os.path.join(out, f"{label}-{name}.speak.log")
        adb("pull", f"{FILES}/speak.log", log)
        if not os.path.exists(log):
            raise RuntimeError(f"{name}: no speak log")
        extra = {}
        if name.startswith("drive"):
            # Android-only: touch to the end of the frame that first shows the result (see PerfTrace.shown).
            launches = gate.launches(log)
            for kind, metric in (("tap-shown", "tap_shown_ms"), ("nav-shown", "folder_shown_ms")):
                later = [x for l in launches for x in l.get(kind, [])[1:]]
                if later:
                    extra[metric] = st.median(later)
        for k, v in list(gate.measure(log, (name, test, scen, rounds, ""), rc).items()) + list(extra.items()):
            key = f"{label}.{k}" if name in ("cold", "burst") else f"{label}.{scen}.{k}"
            vals[key] = round(v, 2)
        print(f"  {name}: done (rc={rc})", flush=True)
    return vals


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--passes", type=int, default=3)
    ap.add_argument("--label", default="android")
    ap.add_argument("--out", default=os.path.expanduser("~/workspace/aac-tools/parity/perf"))
    ap.add_argument("--no-build", action="store_true")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    if not a.no_build:
        b = subprocess.run(["./gradlew", "--console=plain", "-q", "assemblePerf"], cwd=os.path.join(REPO, "android"))
        if b.returncode:
            sys.exit("perf build failed")
    apk = os.path.join(REPO, "android", "app", "build", "outputs", "apk", "perf", "app-perf.apk")
    adb("install", "-r", apk, check=True)
    passes = []
    for i in range(a.passes):
        print(f"pass {i + 1}/{a.passes}", flush=True)
        p = one_pass(a.label, a.out)
        passes.append(p)
        with open(os.path.join(a.out, "results.tsv"), "a") as f:
            f.write(f"{datetime.datetime.now().isoformat(timespec='seconds')}\t{gate.head()}\t{json.dumps(p, sort_keys=True)}\n")
    med = {k: round(st.median([p[k] for p in passes if k in p]), 2) for k in sorted(set().union(*passes))}
    spread = {k: round(max(p[k] for p in passes if k in p) - min(p[k] for p in passes if k in p), 2) for k in med}
    json.dump({"label": a.label, "passes": passes, "median": med, "spread": spread},
              open(os.path.join(a.out, f"{a.label}-summary.json"), "w"), indent=1, sort_keys=True)
    for k in med:
        print(f"{k}\t{med[k]}\t(spread {spread[k]})")


if __name__ == "__main__":
    main()
