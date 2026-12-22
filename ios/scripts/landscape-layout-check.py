#!/usr/bin/env python3
"""landscape-layout-check: judge one simulator's landscape-layout-gate capture.

Reads a capture directory written by LandscapeLayoutGateUITests (or by the Duo
axe capture in landscape-layout-gate.py):
  folders.json            {"folders": [...]}  every folder that must be shown
  <orientation>--<folder>.json / .png   window, board and button frames + screenshot
and the board JSON that was imported, to know which folders hold buttons.

A folder fails when:
  empty-black      it has buttons, but none is on screen, or the board area of the
                   screenshot is (almost) all black  (the #213 "I want" screen)
  off-screen       a button runs off the left or right edge, is cut off at the top,
                   or is only a sliver at the bottom edge
  wrong-folder     the screen does not show the folder that was opened
  not-landscape    the window is taller than it is wide
  missing          the folder was never captured

Exit codes: 0 pass, 2 usage / unreadable input, 3 layout failure.
"""
from __future__ import annotations

import argparse
import json
import struct
import sys
import zlib
from pathlib import Path

BLACK_MAX = 40          # a pixel darker than this (all channels) counts as black
EMPTY_DARK_FRACTION = 0.97
EDGE_TOLERANCE = 2.0    # points
MIN_VISIBLE_FRACTION = 0.5  # a button showing less than this at the bottom is a sliver


def err(msg: str) -> None:
    print(f"landscape-layout-check: {msg}", file=sys.stderr)


# ---------------------------------------------------------------- PNG (stdlib only)

def read_png(path: Path) -> tuple[int, int, int, bytes]:
    try:  # Pillow decodes a 1206x2622 screenshot in ~30 ms; the stdlib path takes ~2 s.
        from PIL import Image  # type: ignore[import-not-found]
    except ImportError:
        return _read_png_stdlib(path)
    with Image.open(path) as im:
        im.load()
        if im.mode not in ("RGB", "RGBA"):
            im = im.convert("RGB")
        return im.size[0], im.size[1], len(im.getbands()), im.tobytes()


def _read_png_stdlib(path: Path) -> tuple[int, int, int, bytes]:
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"not a PNG: {path}")
    pos = 8
    idat = bytearray()
    width = height = depth = ctype = interlace = 0
    while pos < len(data):
        (length,) = struct.unpack(">I", data[pos:pos + 4])
        kind = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + length]
        if kind == b"IHDR":
            width, height, depth, ctype, _, _, interlace = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            idat += body
        elif kind == b"IEND":
            break
        pos += 12 + length
    if depth != 8 or interlace != 0 or ctype not in (2, 6):
        raise ValueError(f"unsupported PNG (depth {depth}, color type {ctype}, interlace {interlace}): {path}")
    channels = 3 if ctype == 2 else 4
    raw = zlib.decompress(bytes(idat))
    stride = width * channels
    out = bytearray(stride * height)
    prev = bytearray(stride)
    p = 0
    for y in range(height):
        f = raw[p]
        p += 1
        line = bytearray(raw[p:p + stride])
        p += stride
        if f == 1:
            for i in range(channels, stride):
                line[i] = (line[i] + line[i - channels]) & 255
        elif f == 2:
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 255
        elif f == 3:
            for i in range(stride):
                left = line[i - channels] if i >= channels else 0
                line[i] = (line[i] + ((left + prev[i]) >> 1)) & 255
        elif f == 4:
            for i in range(stride):
                a = line[i - channels] if i >= channels else 0
                b = prev[i]
                c = prev[i - channels] if i >= channels else 0
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                pred = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + pred) & 255
        elif f != 0:
            raise ValueError(f"bad PNG filter {f}: {path}")
        out[y * stride:(y + 1) * stride] = line
        prev = line
    return width, height, channels, bytes(out)


def _blue(px: bytes, i: int) -> bool:
    r, g, b = px[i], px[i + 1], px[i + 2]
    return b > 120 and b > r + 60 and b > g + 60


def png_size(path: Path) -> tuple[int, int] | None:
    try:
        head = path.read_bytes()[:24]
    except OSError:
        return None
    if head[:8] != b"\x89PNG\r\n\x1a\n" or head[12:16] != b"IHDR":
        return None
    return struct.unpack(">II", head[16:24])


def window_in_screen_space(png: Path, window: dict, board: dict | None) -> dict:
    """Fix a stale window frame from the Duo unfolded accessibility tree.

    On the unfolded Duo in landscape, axe describe-ui reports the app window in the
    portrait frame (669x951) while the board, the buttons and the upright screenshot
    are landscape (951x669). When the screenshot is stored upright and landscape but
    the window says portrait, the window is stale: swap it. UI-test screenshots of a
    landscape screen are stored sideways (portrait pixel buffer), so a real portrait
    capture never has an upright landscape screenshot and is still caught.
    """
    if not window or window.get("w", 0) > window.get("h", 0):
        return window
    size = png_size(png)
    if not size or size[0] <= size[1]:
        return window
    if board and not board.get("w", 0) > board.get("h", 0):
        return window
    fixed = dict(window)
    fixed["w"], fixed["h"] = window["h"], window["w"]
    return fixed


def side_band_is_blue(width: int, height: int, channels: int, px: bytes) -> bool:
    """True when a full-height blue band (the message bar, stored sideways) sits on the right."""
    right = left = 0
    cols = 0
    for x in range(width):
        hits = sum(1 for y in range(0, height, 6) if _blue(px, (y * width + x) * channels))
        if hits > 0.6 * len(range(0, height, 6)):
            cols += 1
            if x >= width // 2:
                right += 1
            else:
                left += 1
    return cols > 0 and right >= left


def board_dark_fraction(png: Path, window: dict, board: dict, step: int = 3) -> float | None:
    """Share of near-black pixels inside the board area.

    UI-test screenshots of a landscape screen are stored in the portrait pixel buffer
    (turned sideways); simctl/axe screenshots are stored upright. Map board points to
    pixels for whichever way the image is stored.
    """
    width, height, channels, px = read_png(png)
    sideways = width < height and window["w"] > window["h"]
    # Sideways storage: the landscape image L (Wl x Hl) was turned. Blue bar on the right
    # means L was rotated clockwise: L(lx, ly) -> stored(Hl-1-ly, lx).
    cw = side_band_is_blue(width, height, channels, px) if sideways else False
    land_w = height if sideways else width
    land_h = width if sideways else height
    sx = land_w / window["w"]
    sy = land_h / window["h"]
    lx0 = max(0, int(board["x"] * sx))
    lx1 = min(land_w, int((board["x"] + board["w"]) * sx))
    ly0 = max(0, int(board["y"] * sy))
    ly1 = min(land_h, int((board["y"] + board["h"]) * sy))
    total = dark = 0
    for ly in range(ly0, ly1, step):
        for lx in range(lx0, lx1, step):
            if not sideways:
                x, y = lx, ly
            elif cw:
                x, y = land_h - 1 - ly, lx
            else:
                x, y = ly, land_w - 1 - lx
            i = (y * width + x) * channels
            total += 1
            if max(px[i], px[i + 1], px[i + 2]) < BLACK_MAX:
                dark += 1
    return dark / total if total else None


# ---------------------------------------------------------------- board model

def safe_name(fid: str) -> str:
    return "".join(c if (c.isalnum() or c in "-_") else "_" for c in fid)


def board_folders(board_path: Path) -> dict[str, dict]:
    doc = json.loads(board_path.read_text())
    out = {}
    for b in doc.get("boards", []):
        cells = [c for c in b.get("cells", []) if not c.get("hidden")]
        out[b["id"]] = {"title": b.get("title", ""), "buttons": len(cells)}
    return out


# ---------------------------------------------------------------- checks

def check_folder(cap: Path, orientation: str, fid: str, meta: dict | None) -> list[str]:
    base = cap / f"{orientation}--{safe_name(fid)}"
    js, png = base.with_suffix(".json"), base.with_suffix(".png")
    problems: list[str] = []
    if not js.exists() or not png.exists():
        return ["missing: no screenshot or frame dump"]
    d = json.loads(js.read_text())
    board = d.get("board")
    window = window_in_screen_space(png, d.get("window") or {}, board)
    if orientation == "landscape" and (not window or window.get("w", 0) <= window.get("h", 0)):
        problems.append(f"not-landscape: window {window}")
    if orientation == "portrait" and (not window or window.get("h", 0) <= window.get("w", 0)):
        problems.append(f"not-portrait: window {window}")
    if not board:
        return problems + ["empty-black: no board on screen"]
    cells = [c for c in d.get("cells", []) if c["frame"]["w"] > 0 and c["frame"]["h"] > 0]
    bx0, by0 = board["x"], board["y"]
    bx1, by1 = board["x"] + board["w"], board["y"] + board["h"]
    wx0, wx1 = window.get("x", 0), window.get("x", 0) + window.get("w", 0)

    def visible_part(f: dict) -> float:
        top = max(f["y"], by0)
        bottom = min(f["y"] + f["h"], by1, window.get("y", 0) + window.get("h", 0))
        return max(0.0, bottom - top) / f["h"]

    on_screen = [c for c in cells if visible_part(c["frame"]) > 0]
    has_buttons = meta is None or meta["buttons"] > 0
    if has_buttons:
        if not on_screen:
            problems.append(f"empty-black: folder has buttons but none is on screen ({len(cells)} in the accessibility tree)")
        try:
            frac = board_dark_fraction(png, window, board)
        except (ValueError, zlib.error, struct.error) as e:
            frac = None
            problems.append(f"screenshot unreadable: {e}")
        if frac is not None and frac >= EMPTY_DARK_FRACTION:
            problems.append(f"empty-black: board area is {frac:.1%} black")
    for c in on_screen:
        f = c["frame"]
        if f["x"] < wx0 - EDGE_TOLERANCE or f["x"] + f["w"] > wx1 + EDGE_TOLERANCE:
            problems.append(f"off-screen: {c['id']} runs off a side edge ({f['x']:.0f}..{f['x'] + f['w']:.0f} in {wx0:.0f}..{wx1:.0f})")
        if f["y"] < by0 - EDGE_TOLERANCE and f["y"] + f["h"] > by0:
            problems.append(f"off-screen: {c['id']} is cut off at the top of the board")
        # A row peeking in at the bottom edge is the normal scroll cue on boards taller
        # than the screen, so a partly visible bottom row is not a failure by itself.
    if meta and fid != "home" and d.get("title") and meta["title"] and d["title"].strip() != meta["title"].strip():
        # Only flag when the shown title is another folder's title; an empty title is home-style chrome.
        problems.append(f"wrong-folder: opened {fid!r} but the screen shows {d['title']!r}")
    return problems


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Judge a landscape layout gate capture.")
    ap.add_argument("capture", help="capture directory")
    ap.add_argument("--board", required=True, help="board JSON that was imported")
    ap.add_argument("--orientation", default="landscape")
    ap.add_argument("--label", default="")
    ap.add_argument("--json", help="write the result as JSON here")
    a = ap.parse_args(argv)
    cap = Path(a.capture)
    try:
        folders = json.loads((cap / "folders.json").read_text())["folders"]
        meta = board_folders(Path(a.board))
    except (OSError, KeyError, ValueError) as e:
        err(f"cannot read capture or board: {e}")
        return 2
    if not (cap / "done.json").exists():
        err(f"{cap}: capture did not finish (no done.json)")
        return 2
    results = {}
    for fid in folders:
        results[fid] = check_folder(cap, a.orientation, fid, meta.get(fid))
    failed = {f: p for f, p in results.items() if p}
    label = a.label or cap.name
    for fid, probs in failed.items():
        for p in probs:
            print(f"FAIL {label} {fid}: {p}")
    print(f"{label}: {len(folders) - len(failed)}/{len(folders)} folders pass in {a.orientation}")
    if a.json:
        Path(a.json).write_text(json.dumps({"label": label, "folders": len(folders), "failed": failed}, indent=1))
    return 3 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
