#!/usr/bin/env python3
"""Turn TLC state graphs into the action traces the apps replay (trace conformance).

For each docs/models/traces/NAME_trace.tla (a model slice that records its action in act), run TLC over the whole
state graph, then write docs/models/traces/NAME.json: one trace per state-graph edge (shortest path from a start
state, then that edge), minus traces that are a prefix of another. Every transition TLC can take is replayed.

  scripts/model-traces.py            regenerate every trace file
  scripts/model-traces.py --check    fail if a committed trace file differs from what TLC generates now

Replayed by ios/BestWishes/BestWishesTests/ModelTraceConformanceTests.swift and
android/app/src/test/java/com/davidgeorgehope/hopesvoice/ModelTraceConformanceTest.kt.
Needs Java 11+ (scripts/check-models.sh downloads and checks tla2tools.jar).
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from collections import deque

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODELS = os.path.join(ROOT, "docs", "models")
TRACES = os.path.join(MODELS, "traces")
VERSION = "1.7.4"


def jar_path():
    if os.environ.get("TLA2TOOLS"):
        return os.environ["TLA2TOOLS"]
    cache = os.environ.get("XDG_CACHE_HOME") or os.path.join(os.path.expanduser("~"), ".cache")
    jar = os.path.join(cache, "hopes-voice-tla", "tla2tools-%s.jar" % VERSION)
    if not os.path.exists(jar):
        # check-models.sh downloads the pinned jar and checks its sha256.
        subprocess.run([os.path.join(ROOT, "scripts", "check-models.sh"), "edit"], check=True, stdout=subprocess.DEVNULL)
    return jar


# ---------------------------------------------------------------- TLA+ values

TOKEN = re.compile(r'\s*(<<|>>|\|->|:>|@@|"(?:[^"\\]|\\.)*"|-?\d+|TRUE|FALSE|[A-Za-z_][A-Za-z0-9_]*|[\[\]{}(),])')


def tokens(text):
    out, pos = [], 0
    text = text.rstrip()
    while pos < len(text):
        m = TOKEN.match(text, pos)
        if not m:
            raise ValueError("cannot read TLA+ value at %r" % text[pos:pos + 40])
        out.append(m.group(1))
        pos = m.end()
    return out


class Parser:
    def __init__(self, text):
        self.t = tokens(text)
        self.i = 0

    def peek(self):
        return self.t[self.i] if self.i < len(self.t) else None

    def take(self, want=None):
        tok = self.t[self.i]
        if want is not None and tok != want:
            raise ValueError("expected %s, got %s" % (want, tok))
        self.i += 1
        return tok

    def items(self, close):
        out = []
        if self.peek() == close:
            self.take(close)
            return out
        while True:
            out.append(self.value())
            if self.peek() == ",":
                self.take(",")
                continue
            self.take(close)
            return out

    def value(self):
        tok = self.peek()
        if tok == "<<":
            self.take()
            return list(self.items(">>"))
        if tok == "{":
            self.take()
            return sorted(self.items("}"), key=canon)
        if tok == "[":
            self.take()
            rec = {}
            while True:
                key = self.take()
                self.take("|->")
                rec[key] = self.value()
                if self.peek() == ",":
                    self.take(",")
                    continue
                self.take("]")
                return rec
        if tok == "(":
            # function literal: (k1 :> v1 @@ k2 :> v2)
            self.take()
            fn = {}
            while True:
                k = self.value()
                self.take(":>")
                fn[canon(k)] = self.value()
                if self.peek() == "@@":
                    self.take("@@")
                    continue
                self.take(")")
                return {"__fn__": fn}
        self.take()
        if tok == "TRUE":
            return True
        if tok == "FALSE":
            return False
        if tok.startswith('"'):
            return json.loads(tok)
        if re.fullmatch(r"-?\d+", tok):
            return int(tok)
        raise ValueError("unknown token %s" % tok)


def parse_value(text):
    p = Parser(text)
    v = p.value()
    if p.peek() is not None:
        raise ValueError("trailing text in %r" % text)
    return v


def canon(v):
    return json.dumps(v, sort_keys=True, separators=(",", ":"))


def fn_map(v):
    """A TLA+ function as a dict keyed by canon(key); the empty function prints as << >>."""
    if isinstance(v, dict) and "__fn__" in v:
        return v["__fn__"]
    if isinstance(v, list):  # a sequence is a function from 1..n
        return {canon(i + 1): x for i, x in enumerate(v)}
    raise ValueError("not a function: %r" % (v,))


# ---------------------------------------------------------------- TLC state graph

def unescape(s):
    out, i = [], 0
    while i < len(s):
        c = s[i]
        if c == "\\" and i + 1 < len(s):
            n = s[i + 1]
            out.append("\n" if n == "n" else n)
            i += 2
            continue
        out.append(c)
        i += 1
    return "".join(out)


NODE = re.compile(r'^(-?\d+) \[label="((?:[^"\\]|\\.)*)"')
EDGE = re.compile(r"^(-?\d+) -> (-?\d+)")


def parse_state(label):
    state, name, buf = {}, None, []
    for line in unescape(label).split("\n"):
        m = re.match(r"^/\\ (\w+) = (.*)$", line)
        if m:
            if name is not None:
                state[name] = parse_value(" ".join(buf))
            name, buf = m.group(1), [m.group(2)]
        else:
            buf.append(line)
    if name is not None:
        state[name] = parse_value(" ".join(buf))
    return state


def state_graph(name):
    work = tempfile.mkdtemp(prefix="hv-traces-")
    try:
        for f in (name + ".tla",):
            shutil.copy(os.path.join(MODELS, f), work)
        for f in (name + "_trace.tla", name + "_trace.cfg"):
            shutil.copy(os.path.join(TRACES, f), work)
        java = os.environ.get("JAVA", "java")
        cmd = [java, "-XX:+UseParallelGC", "-Djava.io.tmpdir=" + work, "-cp", jar_path(), "tlc2.TLC",
               "-workers", "1", "-metadir", os.path.join(work, "states"), "-dump", "dot", os.path.join(work, "graph"),
               "-config", name + "_trace.cfg", name + "_trace.tla"]
        run = subprocess.run(cmd, cwd=work, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
        if run.returncode != 0:
            sys.stderr.write(run.stdout[-4000:])
            raise SystemExit("model-traces: TLC failed on %s_trace (exit %d)" % (name, run.returncode))
        nodes, edges = {}, set()
        with open(os.path.join(work, "graph.dot")) as fh:
            for line in fh:
                m = EDGE.match(line)
                if m:
                    edges.add((m.group(1), m.group(2)))
                    continue
                m = NODE.match(line)
                if m:
                    nodes[m.group(1)] = parse_state(m.group(2))
        return nodes, edges
    finally:
        shutil.rmtree(work, ignore_errors=True)


def edge_cover(nodes, edges):
    """One path per edge: the shortest way from a start state to the edge's source, then the edge."""
    key = {n: canon(s) for n, s in nodes.items()}
    succ = {}
    for a, b in edges:
        succ.setdefault(a, []).append(b)
    for a in succ:
        succ[a].sort(key=lambda n: key[n])
    starts = sorted((n for n, s in nodes.items() if s["act"] == ["Init"]), key=lambda n: key[n])
    parent = {n: None for n in starts}
    queue = deque(starts)
    while queue:
        a = queue.popleft()
        for b in succ.get(a, []):
            if b not in parent:
                parent[b] = a
                queue.append(b)

    def path_to(n):
        out = []
        while n is not None:
            out.append(n)
            n = parent[n]
        return out[::-1]

    paths = [path_to(n) for n in starts if not succ.get(n)]
    for a, b in sorted(edges, key=lambda e: (key[e[0]], key[e[1]])):
        if a in parent:
            paths.append(path_to(a) + [b])
    return [[nodes[n] for n in p] for p in paths]


# ---------------------------------------------------------------- what the apps observe

def step_head(s):
    act = s["act"]
    step = {"do": act[0]}
    if len(act) > 1:
        step["arg"] = act[1]
    return step


def navigation_trace(states):
    first = states[0]
    steps = []
    for s in states[1:]:
        step = step_head(s)
        step["path"] = s["path"]
        step["disk"] = s["disk"]
        steps.append(step)
    return {"folders": first["server"], "homeButton": first["homeBtn"], "steps": steps}


def speech_trace(states):
    first = states[0]
    steps = []
    for before, s in zip(states, states[1:]):
        step = step_head(s)
        step["strip"] = [[c["id"], c["label"]] for c in s["strip"]]
        said = None
        if len(s["heard"]) > len(before["heard"]):
            new = s["heard"][-1]
            said = [c["label"] for c in s["strip"] if c["id"] == new["id"]]
        new_plans = set(fn_map(s["plans"])) - set(fn_map(before["plans"]))
        if new_plans:
            (g,) = new_plans
            labels = {c["id"]: c["label"] for c in before["strip"]}
            said = [labels[i] for i in fn_map(s["plans"])[g]]
        step["said"] = said
        steps.append(step)
    return {"speakOnTap": first["speakOnTap"], "clearAfterSpeak": first["clearAfterSpeak"], "steps": steps}


MODELS_TO_TRACE = {
    "navigation": (navigation_trace, "Home / folder path / Back / relaunch on a server board: folders a (on the root) and b (inside a)."),
    "speech": (speech_trace, "Message bar: tap a word, Back, Clear, Speak; said = what the step starts saying (null: nothing new)."),
}


def drop_prefixes(traces):
    unique = sorted({canon(t): t for t in traces}.values(), key=canon)
    def is_prefix(a, b):
        return (a is not b and {k: v for k, v in a.items() if k != "steps"} == {k: v for k, v in b.items() if k != "steps"}
                and len(a["steps"]) < len(b["steps"]) and b["steps"][:len(a["steps"])] == a["steps"])
    return [t for t in unique if not any(is_prefix(t, u) for u in unique)]


def render(name):
    project, about = MODELS_TO_TRACE[name]
    nodes, edges = state_graph(name)
    traces = drop_prefixes([project(p) for p in edge_cover(nodes, edges)])
    lines = [
        "{",
        '  "model": %s,' % json.dumps(name),
        '  "about": %s,' % json.dumps(about),
        '  "generatedBy": "scripts/model-traces.py from docs/models/traces/%s_trace.tla (TLC %s): %d states, %d transitions",'
        % (name, VERSION, len(nodes), len(edges)),
        '  "traces": [',
    ]
    body = [json.dumps(t, sort_keys=True, separators=(",", ":")) for t in traces]
    lines.append(",\n".join("    " + b for b in body))
    lines += ["  ]", "}", ""]
    return "\n".join(lines), len(traces), sum(len(t["steps"]) for t in traces)


def main(argv):
    check = "--check" in argv
    failed = False
    for name in sorted(MODELS_TO_TRACE):
        text, count, steps = render(name)
        out = os.path.join(TRACES, name + ".json")
        if check:
            old = open(out).read() if os.path.exists(out) else ""
            if old != text:
                print("FAIL  %s: docs/models/traces/%s.json is not what TLC generates; run scripts/model-traces.py" % (name, name))
                failed = True
            else:
                print("ok    %s  (%d traces, %d steps)" % (name, count, steps))
        else:
            with open(out, "w") as fh:
                fh.write(text)
            print("wrote docs/models/traces/%s.json  (%d traces, %d steps)" % (name, count, steps))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
