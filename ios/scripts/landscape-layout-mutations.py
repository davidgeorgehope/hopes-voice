#!/usr/bin/env python3
"""landscape-layout-mutations: prove landscape-layout-check.py fails on bad layouts.

Copies a passing landscape capture, breaks one folder in each copy the way a real
layout bug would, and checks the verdict:
  baseline   unchanged capture                         must pass (exit 0)
  black      the board area painted black               must fail (exit 3, empty-black)
  below      every button pushed below the board        must fail (exit 3, empty-black)
  missing    one folder's frame dump and screenshot gone must fail (exit 3, missing)
  edge       one button moved past the right edge       must fail (exit 3, off-screen)
  portrait   one capture taken with a portrait window   must fail (exit 3, not-landscape)
             (and a portrait-shaped screenshot when the capture stores screenshots upright)
  unfinished capture without done.json                  must error (exit 2)

usage: landscape-layout-mutations.py CAPTURE_DIR --board JSON [--work DIR]
Exit codes: 0 every mutation got the expected verdict, 1 otherwise, 2 usage error.
"""
from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
CHECK = HERE / "landscape-layout-check.py"


def safe_name(fid: str) -> str:
    return "".join(c if (c.isalnum() or c in "-_") else "_" for c in fid)


def write_png(path: Path, width: int, height: int, rgb: tuple[int, int, int]) -> None:
    import struct
    import zlib

    def chunk(kind: bytes, body: bytes) -> bytes:
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)

    row = b"\x00" + bytes(rgb) * width
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(row * height, 6))
                     + chunk(b"IEND", b""))


def png_size(path: Path) -> tuple[int, int] | None:
    head = path.read_bytes()[:24]
    if head[:8] != b"\x89PNG\r\n\x1a\n" or head[12:16] != b"IHDR":
        return None
    import struct
    return struct.unpack(">II", head[16:24])


def screen_right(d: dict, png: Path) -> float:
    """Right edge of the screen in points. On the unfolded Duo, axe reports the window in the
    portrait frame while the upright screenshot is landscape; then the screen width is the
    window's height."""
    w = d["window"]
    right = w["x"] + w["w"]
    size = png_size(png)
    if size and size[0] > size[1] and w["w"] <= w["h"]:
        right = w["x"] + w["h"]
    return right


def rotate_png(path: Path) -> None:
    from PIL import Image  # type: ignore[import-not-found]
    with Image.open(path) as im:
        im.transpose(Image.Transpose.ROTATE_90).save(path)


def load(cap: Path, fid: str) -> tuple[Path, dict]:
    js = cap / f"landscape--{safe_name(fid)}.json"
    return js, json.loads(js.read_text())


def folders_with_buttons(cap: Path, board: Path) -> list[str]:
    doc = json.loads(board.read_text())
    counts = {b["id"]: len([c for c in b.get("cells", []) if not c.get("hidden")]) for b in doc["boards"]}
    out = []
    for fid in json.loads((cap / "folders.json").read_text())["folders"]:
        js = cap / f"landscape--{safe_name(fid)}.json"
        if counts.get(fid, 0) > 0 and js.exists() and json.loads(js.read_text()).get("cells"):
            out.append(fid)
    return out


def mutate(kind: str, cap: Path, fid: str) -> None:
    js, d = load(cap, fid)
    png = js.with_suffix(".png")
    if kind == "black":
        px = d.get("screenshotPixels") or {}
        w, h = int(px.get("w") or 0), int(px.get("h") or 0)
        if not w or not h:
            from PIL import Image  # type: ignore[import-not-found]
            w, h = Image.open(png).size
        write_png(png, w, h, (0, 0, 0))
    elif kind == "below":
        board = d["board"]
        for c in d["cells"]:
            c["frame"]["y"] = board["y"] + board["h"] + 30
        js.write_text(json.dumps(d))
    elif kind == "missing":
        js.unlink()
        png.unlink(missing_ok=True)
    elif kind == "edge":
        c = d["cells"][0]
        right = screen_right(d, png)
        c["frame"]["x"] = right - 10
        js.write_text(json.dumps(d))
    elif kind == "portrait":
        # A real portrait capture: the window is portrait and, for an axe (Duo) capture
        # stored upright, the screenshot is portrait-shaped too. Turn a landscape-shaped
        # screenshot so the mutation looks like a real portrait capture.
        # Make the window portrait (on the unfolded Duo the recorded window is already in the
        # portrait frame, so only swap when it is landscape).
        if d["window"]["w"] > d["window"]["h"]:
            d["window"]["w"], d["window"]["h"] = d["window"]["h"], d["window"]["w"]
        js.write_text(json.dumps(d))
        size = png_size(png)
        if size and size[0] > size[1]:
            rotate_png(png)
    elif kind == "unfinished":
        (cap / "done.json").unlink()


def judge(cap: Path, board: Path) -> tuple[int, str]:
    p = subprocess.run([sys.executable, str(CHECK), str(cap), "--board", str(board)], capture_output=True, text=True)
    return p.returncode, p.stdout + p.stderr


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Mutation-test landscape-layout-check.py on a passing capture.")
    ap.add_argument("capture")
    ap.add_argument("--board", required=True)
    ap.add_argument("--work", help="where to put mutated copies (default: a temporary directory)")
    a = ap.parse_args(argv)
    src, board = Path(a.capture), Path(a.board).expanduser()
    if not (src / "done.json").exists():
        print(f"landscape-layout-mutations: {src} is not a finished capture", file=sys.stderr)
        return 2
    work = Path(a.work) if a.work else Path(tempfile.mkdtemp(prefix="landscape-mutations-"))
    work.mkdir(parents=True, exist_ok=True)
    targets = folders_with_buttons(src, board)
    if len(targets) < 2:
        print("landscape-layout-mutations: need at least two folders with buttons", file=sys.stderr)
        return 2
    first, second = targets[0], targets[1]
    cases = [
        ("baseline", None, 0, ""),
        ("black", first, 3, "empty-black"),
        ("below", first, 3, "empty-black"),
        ("missing", second, 3, "missing"),
        ("edge", second, 3, "off-screen"),
        ("portrait", second, 3, "not-landscape"),
        ("unfinished", None, 2, "did not finish"),
    ]
    bad = 0
    for kind, fid, want_rc, want_text in cases:
        cap = work / kind
        shutil.rmtree(cap, ignore_errors=True)
        shutil.copytree(src, cap)
        if kind != "baseline":
            mutate(kind, cap, fid or first)
        rc, out = judge(cap, board)
        ok = rc == want_rc and (want_text in out if want_text else True)
        bad += 0 if ok else 1
        print(f"{'OK  ' if ok else 'BAD '} {kind}: exit {rc} (want {want_rc})")
        for line in out.splitlines():
            if line.startswith("FAIL"):
                print(f"       {line}")
    print(f"landscape-layout-mutations: {len(cases) - bad}/{len(cases)} as expected")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
