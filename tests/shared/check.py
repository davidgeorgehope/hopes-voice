#!/usr/bin/env python3
"""Judges one platform's run of tests/shared/behavior-spec.json.

  check.py --validate            the spec, fixture and known-gaps file are well formed (CI, no device)
  check.py --parity              parity.json names only tests that exist, and every one-platform feature has an issue
  check.py ios|android DIR       DIR holds <scenario>.json (what the runner saw) and the app's speak log:
                                 <scenario>.speak.log per scenario, or one speak.log with "spec-scenario <id>" markers

Every expected strip, tile and spoken utterance is a check. A failing check listed in known-gaps.json (with its issue)
is XFAIL; any other failure is FAIL; a listed check that now passes is STALE (remove it from known-gaps.json).
Exit 0 only with no FAIL and no STALE. Writes DIR/report.md.
"""
import json, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
SPEC = json.load(open(os.path.join(HERE, "behavior-spec.json")))
GAPS = json.load(open(os.path.join(HERE, "known-gaps.json")))["gaps"]
ACTIONS = {"launch", "relaunch", "tap_word", "tap_folder", "back", "home", "speak", "tap_bar", "backspace", "clear"}


def validate():
    problems = []
    ids = set()
    for s in SPEC["scenarios"]:
        if s["id"] in ids: problems.append(f"duplicate scenario {s['id']}")
        ids.add(s["id"])
        steps = set()
        for st in s["steps"]:
            if st["action"] not in ACTIONS: problems.append(f"{s['id']}/{st['id']}: unknown action {st['action']}")
            if st["action"] in ("tap_word", "tap_folder") and not st.get("label"): problems.append(f"{s['id']}/{st['id']}: no label")
            if st.get("import") and not os.path.exists(os.path.join(HERE, st["import"])): problems.append(f"missing fixture {st['import']}")
            if st["id"] in steps: problems.append(f"{s['id']}: duplicate step {st['id']}")
            steps.add(st["id"])
    for g in GAPS:
        if g.get("platform") not in ("ios", "android") or not str(g.get("issue", "")).isdigit() or not g.get("check") \
                or g.get("form") not in (None, "phone", "tablet"):
            problems.append(f"bad known gap {g}")
    r = subprocess.run([sys.executable, os.path.join(HERE, "make-fixture.py"), "--check"], capture_output=True, text=True)
    if r.returncode: problems.append(r.stdout.strip())
    print("\n".join(problems) or "spec, fixtures and known gaps OK")
    return 1 if problems else 0


def evidence_path(ref):
    root = os.path.abspath(os.path.join(HERE, "..", ".."))
    kind, _, name = ref.partition("/")
    if ref.startswith("spec:"):
        return None if any(s["id"] == ref[5:] for s in SPEC["scenarios"]) else f"no spec scenario {ref[5:]}"
    path = {"BestWishesTests": f"ios/BestWishes/BestWishesTests/{name}.swift",
            "BestWishesUITests": f"ios/BestWishes/BestWishesUITests/{name}.swift",
            "test": f"android/app/src/test/java/com/davidgeorgehope/hopesvoice/{name}.kt",
            "androidTest": f"android/app/src/androidTest/java/com/davidgeorgehope/hopesvoice/{name}.kt"}.get(kind)
    if path is None: return f"unknown evidence kind {ref}"
    return None if os.path.exists(os.path.join(root, path)) else f"missing {path}"


def parity():
    problems = []
    for f in json.load(open(os.path.join(HERE, "parity.json")))["features"]:
        fid, status = f["id"], f["status"]
        for side in ("ios", "android"):
            for ref in f[side]:
                if (err := evidence_path(ref)): problems.append(f"{fid}: {err}")
        if status == "both" and not (f["ios"] and f["android"]):
            problems.append(f"{fid}: on both platforms but missing a test on one side")
        elif status in ("ios-only", "android-only"):
            have, lack = ("ios", "android") if status == "ios-only" else ("android", "ios")
            if not f[have]: problems.append(f"{fid}: {status} without a {have} test")
            if f[lack]: problems.append(f"{fid}: {status} but lists {lack} tests; set status to both and close #{f.get('issue')}")
            if not str(f.get("issue") or "").isdigit(): problems.append(f"{fid}: {status} needs an issue number")
        elif status != "both":
            problems.append(f"{fid}: unknown status {status}")
    print("\n".join(problems) or "parity.json OK")
    return 1 if problems else 0


def spoken_ios(lines):
    out, sentence, want = [], [], 0
    for raw in lines:
        line = re.sub(r"^Hope.s Voice: ", "", raw.rstrip("\n"))
        if m := re.match(r"speak utterance slug=\S+ word=.*? text=(.*)$", line): out.append(m.group(1))
        elif m := re.match(r"speak (?:device voice )?slug=\S+ word=(.*?)(?: audio=.*)?$", line): out.append(m.group(1))
        elif line.startswith("speak recorded voice slug="): out.append("<recording>")
        elif m := re.match(r"speak typed text=(.*)$", line): out.append(m.group(1))
        elif m := re.match(r"speak-strip start count=(\d+)", line): sentence, want = [], int(m.group(1))
        elif m := re.match(r"speak-strip queue \[\d+/\d+\] slug=\S+ word=(.*?)(?: audio=.*)?$", line):
            sentence.append(m.group(1))
            if len(sentence) == want: out.append(" ".join(sentence)); sentence, want = [], 0
    return out


def spoken_android(lines):
    out = []
    for line in lines:
        line = line.rstrip("\n")
        if line.startswith("utterance text="): out.append(line[len("utterance text="):])
        elif line.startswith("clip text="): out.append(line[len("clip text="):])
        elif line.startswith("recording bytes="): out.append("<recording>")
    return out


def speak_lines(d, sid):
    per = os.path.join(d, f"{sid}.speak.log")
    if os.path.exists(per): return open(per, errors="replace").readlines()
    one = os.path.join(d, "speak.log")
    if not os.path.exists(one): return None
    lines, on = [], False
    for line in open(one, errors="replace"):
        if line.startswith("spec-scenario "): on = line.split()[1] == sid; continue
        if on: lines.append(line)
    return lines


def judge(platform, d):
    rows = []  # (scenario, check, ok, detail)
    forms = {}  # scenario -> the form factor the runner reported (phone/tablet), if any
    for s in SPEC["scenarios"]:
        sid = s["id"]
        path = os.path.join(d, f"{sid}.json")
        if not os.path.exists(path):
            rows.append((sid, "ran", False, f"no {sid}.json (runner did not finish)")); continue
        run = json.load(open(path))
        forms[sid] = run.get("form")
        seen = {st["id"]: st for st in run["steps"]}
        for st in s["steps"]:
            o = seen.get(st["id"])
            if o is None: rows.append((sid, f"{st['id']}.ran", False, "step missing")); continue
            if o.get("error"): rows.append((sid, f"{st['id']}.action", False, o["error"]))
            exp = st.get("expect", {})
            if "strip" in exp:
                rows.append((sid, f"{st['id']}.strip", o.get("strip") == exp["strip"], f"saw {o.get('strip')} want {exp['strip']}"))
            tiles = o.get("tiles", {})
            for label in exp.get("visible", []):
                rows.append((sid, f"{st['id']}.visible:{label}", tiles.get(label) is True, "not on screen"))
            for label in exp.get("absent", []):
                rows.append((sid, f"{st['id']}.absent:{label}", tiles.get(label) is False, "still on screen"))
        lines = speak_lines(d, sid)
        got = None if lines is None else (spoken_ios if platform == "ios" else spoken_android)(lines)
        rows.append((sid, "spoken", got == s["spoken"], f"heard {got} want {s['spoken']}"))
    gaps = [g for g in GAPS if g["platform"] == platform and g.get("form") in (None, forms.get(g["scenario"]))]
    known = {(g["scenario"], g["check"]): g["issue"] for g in gaps}
    sometimes = {(g["scenario"], g["check"]) for g in gaps if g.get("intermittent")}
    report, bad = [f"# Shared behavior spec: {platform}", "", "| scenario | check | result | detail |", "| --- | --- | --- | --- |"], 0
    counts = {}
    for sid, check, ok, detail in rows:
        issue = known.get((sid, check))
        status = ("STALE" if issue and (sid, check) not in sometimes else "PASS") if ok else ("XFAIL" if issue else "FAIL")
        counts[status] = counts.get(status, 0) + 1
        if status in ("FAIL", "STALE"): bad += 1
        note = (f"#{issue} " if issue else "") + ("" if ok else detail) + (" (fixed? remove from known-gaps.json)" if status == "STALE" else "")
        report.append(f"| {sid} | {check} | {status} | {note.strip()} |")
    summary = ", ".join(f"{v} {k}" for k, v in sorted(counts.items()))
    report += ["", f"{platform}: {summary}"]
    open(os.path.join(d, "report.md"), "w").write("\n".join(report) + "\n")
    for line in report[4:]:
        if "| PASS |" not in line: print(line)
    return 1 if bad else 0


if __name__ == "__main__":
    if sys.argv[1:2] == ["--validate"]: sys.exit(validate())
    if sys.argv[1:2] == ["--parity"]: sys.exit(parity())
    if len(sys.argv) != 3 or sys.argv[1] not in ("ios", "android"): sys.exit(__doc__)
    sys.exit(judge(sys.argv[1], sys.argv[2]))
