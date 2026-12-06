#!/usr/bin/env python3
"""Speed-regression gate for Hope's Voice, run on the Mac mini's simulators (CI's hosted runners are too noisy).

  perf-gate.sh                 check this checkout against ios/perf/baseline.json (exit 0 PASS, 1 FAIL, 2 could not run, 3 gate files moved)
  perf-gate.sh --range A..B    same, and name the commit range in the report
  perf-gate.sh --init          first baseline (refuses if one exists): PASSES repeated runs, medians + run-to-run spread
  perf-gate.sh --rebaseline    new baseline only when strictly faster: no metric over its budget, at least one better beyond its margin
  perf-gate.sh --lock          re-hash the gate files after an intentional gate edit (refuses if the baseline itself changed)

Rules enforced here, not in prose:
- The baseline and the gate files are hash-locked in a mini-local lock file; a changed file fails the gate (exit 3).
- Budget per metric = baseline median + max(absolute floor, 20% of the median, 2x the run-to-run spread).
- One run over budget is not a failure: the whole run is repeated, and only a metric over budget in both runs fails.
- Every run is appended to an untracked results.tsv next to the lock.
"""
import argparse, datetime, hashlib, json, os, re, shutil, statistics as st, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
PROJ = os.path.join(REPO, "ios", "BestWishes")
BASELINE = os.path.join(REPO, "ios", "perf", "baseline.json")
STATE = os.path.expanduser(os.environ.get("HV_PERFGATE_HOME", "~/workspace/aac-tools/perfgate"))
LOCK, RESULTS = os.path.join(STATE, "gate.lock"), os.path.join(STATE, "results.tsv")
LOCKED = [
    "ios/perf/baseline.json",
    "ios/scripts/perf-gate.sh", "ios/scripts/perf-gate.py", "ios/scripts/perf-sim.sh", "ios/scripts/perf-report.py",
    "ios/scripts/make-perf-board.swift",
    "ios/BestWishes/BestWishesUITests/PerfDriveUITests.swift",
    "ios/BestWishes/BestWishesUITests/FirstTapColdUITests.swift",
    "ios/BestWishes/BestWishesUITests/BurstTapUITests.swift",
    "ios/BestWishes/BestWishes/PerfTrace.swift",
]
RUNTIME = "com.apple.CoreSimulator.SimRuntime.iOS-26-5"
SIMS = {  # fixed, gate-only simulators (created on first use)
    "iphone": ("HV-gate iPhone 17 Pro", "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro"),
    "ipad": ("HV-gate iPad Pro 13", "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB"),
}
# name, UI test, scenario, rounds, perf-report args
RUNS = [
    ("drive-starter", "PerfDriveUITests", "starter", 5, ""),
    ("drive-large", "PerfDriveUITests", "large", 4, ""),
    ("cold", "FirstTapColdUITests", "starter", 6, ""),
    ("burst", "BurstTapUITests", "large", 6, "--burst"),
]
FLOOR = {"cold_first_tap_ms": 10.0, "tap_settle_ms": 10.0, "folder_open_ms": 10.0, "folder_open_cold_ms": 10.0,
         "dropped_pct": 3.0, "burst_block_ms": 15.0, "burst_tap_p50_ms": 10.0}
REL, SPREAD_K, PASSES = 0.20, 2.0, 3


def sh(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def sha(path):
    return hashlib.sha256(open(path, "rb").read()).hexdigest() if os.path.exists(path) else "missing"


def head():
    return sh(["git", "-C", REPO, "rev-parse", "--short", "HEAD"]).stdout.strip()


def dirty():
    return bool(sh(["git", "-C", REPO, "status", "--porcelain", "--", "ios"]).stdout.strip())


# ---------- lock ----------
def hashes():
    return {p: sha(os.path.join(REPO, p)) for p in LOCKED}


def verify_lock():
    if not os.path.exists(LOCK):
        return ["no lock file (run --init)"]
    lock = json.load(open(LOCK))
    return [p for p, h in hashes().items() if lock.get(p) != h]


def write_lock():
    os.makedirs(STATE, exist_ok=True)
    json.dump(hashes(), open(LOCK, "w"), indent=1, sort_keys=True)


# ---------- measuring ----------
def sim_udid(kind):
    name, dtype = SIMS[kind]
    devs = json.loads(sh(["xcrun", "simctl", "list", "devices", "-j"]).stdout)["devices"]
    for d in devs.get(RUNTIME, []):
        if d["name"] == name and d.get("isAvailable", True):
            return d["udid"]
    r = sh(["xcrun", "simctl", "create", name, dtype, RUNTIME])
    if r.returncode:
        raise RuntimeError(f"cannot create {name}: {r.stderr.strip()}")
    return r.stdout.strip()


def launches(log):
    out, cur = [], None
    for line in open(log, errors="replace"):
        if "perf burst-start" in line and cur is not None:
            cur = {"_burst": True}; out.append(cur); continue
        m = re.search(r"perf kind=(\S+) ms=([\d.]+)", line)
        if not m:
            continue
        kind, ms = m.group(1), float(m.group(2))
        if kind == "launch-to-appear" or cur is None:
            cur = {}; out.append(cur)
        cur.setdefault(kind, []).append(ms)
    return out


def measure(log, run, rc):
    L = launches(log)
    m = {}
    if run[0].startswith("drive"):
        later = [x for l in L for x in l.get("tap", [])[1:]]
        opens = [x for l in L for x in l.get("nav-open", [])[1:]]
        cold_opens = [l["nav-open"][0] for l in L if l.get("nav-open")]
        if later: m["tap_settle_ms"] = st.median(later)
        if opens: m["folder_open_ms"] = st.median(opens)
        if cold_opens: m["folder_open_cold_ms"] = st.median(cold_opens)
    elif run[0] == "cold":
        firsts = [l["audio"][0] for l in L if "launch-to-appear" in l and l.get("audio")]
        if firsts: m["cold_first_tap_ms"] = st.median(firsts)
    elif run[0] == "burst":
        last = L[-1] if L else {}
        if last.get("tap"): m["burst_tap_p50_ms"] = st.median(last["tap"])
        m["burst_block_ms"] = max(last.get("block", [0.0]))
        fr = [l for l in open(log, errors="replace") if "perf burst-frames" in l]
        f = re.search(r"drawn=(\d+) lost=(\d+)", fr[-1]) if fr else None
        if f:
            drawn, lost = int(f.group(1)), int(f.group(2))
            m["dropped_pct"] = 100.0 * lost / max(1, drawn + lost)
        m["burst_ok"] = 1.0 if rc == 0 else 0.0
    return m


def one_pass(out):
    """Build once per simulator, run every scenario, return {metric_key: value}."""
    os.makedirs(out, exist_ok=True)
    f = sh(["sh", os.path.join(HERE, "fetch-onnxruntime.sh")])  # git-ignored vendor framework; pinned, idempotent
    if f.returncode:
        raise RuntimeError(f"fetch-onnxruntime.sh failed: {f.stderr.strip()[-300:]}")
    vals = {}
    for kind in SIMS:
        udid = sim_udid(kind)
        dd = os.path.join(STATE, "dd", kind)
        sh(["xcrun", "simctl", "boot", udid]); sh(["xcrun", "simctl", "bootstatus", udid, "-b"])
        b = sh(["xcodebuild", "build-for-testing", "-project", "BestWishes.xcodeproj", "-scheme", "BestWishes",
                "-configuration", "Release", "ENABLE_TESTABILITY=YES", "-destination", f"platform=iOS Simulator,id={udid}",
                "-derivedDataPath", dd], cwd=PROJ)
        open(os.path.join(out, f"{kind}-build.log"), "w").write(b.stdout[-20000:] + b.stderr[-20000:])
        if b.returncode:
            raise RuntimeError(f"build failed for {kind} (see {out}/{kind}-build.log)")
        for run in RUNS:
            name, test, scen, rounds, rargs = run
            o = os.path.join(out, f"{kind}-{name}")
            env = dict(os.environ, PERF_PREBUILT="1", PERF_DD=dd, PERF_TEST=test, REPORT_ARGS=rargs)
            r = sh(["zsh", os.path.join(HERE, "perf-sim.sh"), udid, PROJ, o, str(rounds), scen], env=env)
            open(o + ".out", "w").write(r.stdout + r.stderr)
            log = os.path.join(o, "speak.log")
            if "TEST EXECUTE SUCCEEDED" not in r.stdout or not os.path.exists(log):
                raise RuntimeError(f"{kind} {name}: UI run failed (see {o}.out and {o}/ui.log)")
            for k, v in measure(log, run, r.returncode).items():
                key = f"{kind}.{k}" if name in ("cold", "burst") else f"{kind}.{scen}.{k}"
                vals[key] = round(v, 2)
        sh(["xcrun", "simctl", "shutdown", udid])
    return vals


# ---------- judging ----------
def floor_for(key):
    return FLOOR[key.rsplit(".", 1)[1]]


def make_baseline(passes, commit):
    metrics, burst = {}, {}
    for key in sorted(set().union(*passes)):
        runs = [p[key] for p in passes if key in p]
        if key.endswith("burst_ok"):
            burst[key] = runs; continue
        med = st.median(runs); spread = max(runs) - min(runs)
        margin = max(floor_for(key), REL * med, SPREAD_K * spread)
        metrics[key] = {"median": round(med, 2), "runs": runs, "spread": round(spread, 2),
                        "margin": round(margin, 2), "budget": round(med + margin, 2)}
    return {
        "about": "Speed baseline for ios/scripts/perf-gate.sh. Lower is better. budget = median + max(floor, 20% of median, 2x spread). "
                 "Change only with perf-gate.sh --rebaseline (strictly faster) - the file is hash-locked.",
        "commit": commit, "created": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
        "runtime": RUNTIME, "simulators": {k: v[0] for k, v in SIMS.items()}, "passes": len(passes),
        "scenarios": [{"name": r[0], "test": r[1], "scenario": r[2], "rounds": r[3]} for r in RUNS],
        "metrics": metrics,
        # the burst budget (perf-report.py --burst) is enforced only where it passed in every baseline run
        "burst_budget_enforced": {k.split(".")[0]: all(v == 1.0 for v in runs) for k, runs in burst.items()},
    }


def over(base, vals):
    bad = {}
    for key, b in base["metrics"].items():
        v = vals.get(key)
        if v is None or v > b["budget"]:
            bad[key] = v
    for kind, enforced in base.get("burst_budget_enforced", {}).items():
        if enforced and vals.get(f"{kind}.burst_ok") != 1.0:
            bad[f"{kind}.burst_ok"] = vals.get(f"{kind}.burst_ok")
    return bad


def table(base, runs):
    lines = [f"{'metric':38} {'baseline':>9} {'budget':>8} " + " ".join(f"{'run' + str(i + 1):>8}" for i in range(len(runs)))]
    for key, b in base["metrics"].items():
        cells = []
        for r in runs:
            v = r.get(key)
            cells.append(f"{'-' if v is None else f'{v:.1f}':>7}{'!' if v is None or v > b['budget'] else ' '}")
        lines.append(f"{key:38} {b['median']:9.1f} {b['budget']:8.1f} " + " ".join(cells))
    for kind, enf in base.get("burst_budget_enforced", {}).items():
        lines.append(f"{kind + '.burst_budget':38} {'enforced' if enf else 'info only':>18} " +
                     " ".join(f"{'PASS' if r.get(kind + '.burst_ok') == 1.0 else 'FAIL':>8}" for r in runs))
    return "\n".join(lines)


def log_row(mode, verdict, vals, note=""):
    os.makedirs(STATE, exist_ok=True)
    new = not os.path.exists(RESULTS)
    with open(RESULTS, "a") as f:
        if new:
            f.write("time\tmode\tcommit\tdirty\tverdict\tnote\tmetrics\n")
        f.write("\t".join([datetime.datetime.now().strftime("%Y-%m-%d %H:%M"), mode, head(), str(dirty()), verdict,
                           note.replace("\t", " "), json.dumps(vals, sort_keys=True)]) + "\n")


def main():
    ap = argparse.ArgumentParser()
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--init", action="store_true"); g.add_argument("--rebaseline", action="store_true"); g.add_argument("--lock", action="store_true")
    ap.add_argument("--range", default="")
    ap.add_argument("--passes", type=int, default=PASSES)
    a = ap.parse_args()
    os.makedirs(STATE, exist_ok=True)
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    out = os.path.join(STATE, "runs", f"{stamp}-{head()}")
    commit = head()

    if a.lock:
        if os.path.exists(LOCK) and json.load(open(LOCK)).get("ios/perf/baseline.json") != sha(BASELINE):
            print("REFUSED: ios/perf/baseline.json changed; only --rebaseline may change it"); return 3
        moved = verify_lock(); write_lock(); log_row("lock", "LOCKED", {}, "relocked: " + ",".join(moved))
        print("relocked gate files:", ", ".join(moved) or "(none changed)"); return 0

    if a.init:
        if os.path.exists(BASELINE):
            print("REFUSED: a baseline exists; use --rebaseline"); return 3
        passes = [one_pass(f"{out}/pass{i + 1}") for i in range(a.passes)]
        base = make_baseline(passes, commit)
        os.makedirs(os.path.dirname(BASELINE), exist_ok=True)
        json.dump(base, open(BASELINE, "w"), indent=1); open(BASELINE, "a").write("\n")
        write_lock()
        for p in passes: log_row("init", "BASELINE", p)
        print(table(base, passes)); print(f"BASELINE WRITTEN: {BASELINE} ({a.passes} runs at {commit})"); return 0

    moved = verify_lock()
    if moved:
        msg = "GATE FILES MOVED (hash lock): " + ", ".join(moved)
        log_row("rebaseline" if a.rebaseline else "check", "MOVED", {}, msg); print(msg); return 3
    base = json.load(open(BASELINE))

    if a.rebaseline:
        passes = [one_pass(f"{out}/pass{i + 1}") for i in range(a.passes)]
        new = make_baseline(passes, commit)
        worse = {k: m["median"] for k, m in new["metrics"].items() if k in base["metrics"] and m["median"] > base["metrics"][k]["budget"]}
        missing = [k for k in base["metrics"] if k not in new["metrics"]]
        better = [k for k, m in new["metrics"].items() if k in base["metrics"]
                  and m["median"] < base["metrics"][k]["median"] - base["metrics"][k]["margin"]]
        print(table(base, passes))
        ok = not worse and not missing and better
        for p in passes: log_row("rebaseline", "KEEP" if ok else "REJECT", p)
        if not ok:
            print(f"REBASELINE REFUSED: worse={worse} missing={missing} better-beyond-noise={better}"); return 1
        json.dump(new, open(BASELINE, "w"), indent=1); open(BASELINE, "a").write("\n"); write_lock()
        print(f"REBASELINED (faster on {', '.join(better)}); commit ios/perf/baseline.json"); return 0

    runs = []
    for i in range(2):  # second run only to confirm a miss
        vals = one_pass(f"{out}/run{i + 1}")
        runs.append(vals)
        bad = over(base, vals)
        log_row("check", "ok" if not bad else "over", vals, a.range)
        if not bad:
            break
    fails = set(over(base, runs[0]))
    for r in runs[1:]:
        fails &= set(over(base, r))
    verdict = "FAIL" if fails else "PASS"
    report = [f"SPEED GATE {verdict} at {commit}{' (' + a.range + ')' if a.range else ''}{' [uncommitted changes]' if dirty() else ''}",
              f"simulators: {', '.join(v[0] for v in SIMS.values())} ({RUNTIME.rsplit('.', 1)[1]}), baseline {base['commit']}",
              table(base, runs)]
    if fails:
        report.append("over budget in every run: " + ", ".join(sorted(fails)))
    elif len(runs) > 1:
        report.append("first run missed a budget, the confirming run did not: not a regression")
    text = "\n".join(report)
    os.makedirs(out, exist_ok=True)
    open(os.path.join(out, "report.txt"), "w").write(text + "\n")
    json.dump({"verdict": verdict, "commit": commit, "range": a.range, "fails": sorted(fails), "runs": runs},
              open(os.path.join(out, "report.json"), "w"), indent=1)
    log_row("check", verdict, runs[-1], a.range)
    print(text); print(f"report: {out}/report.txt")
    return 1 if fails else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except RuntimeError as e:
        print(f"SPEED GATE COULD NOT RUN: {e}"); log_row("check", "ERROR", {}, str(e)); sys.exit(2)
