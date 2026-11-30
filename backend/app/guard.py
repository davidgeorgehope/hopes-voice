"""Who is asking, how much they may generate, and what it cost.

Every app install sends an anonymous install ID (a random UUID made on first launch) in
``X-Install-ID``. Boards are stored per install ID. Reads without one get the frozen
legacy board (older app builds); writes without one are refused.

Generation limits apply only to cache misses (a real xAI call). Cache hits are free and
only counted. Counts are kept per UTC day in ``system/usage/<date>.json``: global, per
install, and per hashed client IP (the raw IP is never stored).
"""

from __future__ import annotations

import contextvars
import hashlib
import hmac
import json
import os
import re
import threading
import time
from collections import defaultdict, deque
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any

from fastapi import HTTPException, Request

INSTALL_HEADER = "x-install-id"
SEED_HEADER = "x-board-seed"
_INSTALL_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9-]{15,63}$")

COUNTERS = ("image_hit", "image_miss", "tts_hit", "tts_miss", "blocked", "rate_limited")


def _env_int(name: str, default: int) -> int:
    try:
        return int(os.environ.get(name, "").strip() or default)
    except ValueError:
        return default


def limits() -> dict[str, int]:
    """Read on each call so ops can change them with an env edit + restart, and tests can patch."""
    return {
        "install_image_daily": _env_int("HOPESVOICE_INSTALL_IMAGE_DAILY_CAP", 12),
        "ip_image_daily": _env_int("HOPESVOICE_IP_IMAGE_DAILY_CAP", 25),
        "install_tts_daily": _env_int("HOPESVOICE_INSTALL_TTS_DAILY_CAP", 60),
        "ip_tts_daily": _env_int("HOPESVOICE_IP_TTS_DAILY_CAP", 120),
        "global_tts_daily": _env_int("HOPESVOICE_TTS_DAILY_CAP", 300),
        "install_writes_per_minute": _env_int("HOPESVOICE_INSTALL_WRITES_PER_MINUTE", 30),
        "ip_writes_per_minute": _env_int("HOPESVOICE_IP_WRITES_PER_MINUTE", 60),
    }


@dataclass(frozen=True)
class Actor:
    install_id: str | None
    seed: str  # "legacy" or "starter"
    ip_hash: str
    admin: bool = False


current_actor: contextvars.ContextVar[Actor | None] = contextvars.ContextVar("current_actor", default=None)


def client_ip(request: Request) -> str:
    """The service listens on localhost behind the Cloudflare tunnel, so trust its headers."""
    for header in ("cf-connecting-ip", "x-real-ip"):
        value = request.headers.get(header, "").strip()
        if value:
            return value
    forwarded = request.headers.get("x-forwarded-for", "")
    if forwarded.strip():
        return forwarded.split(",")[0].strip()
    return request.client.host if request.client else "unknown"


def _ip_hash(ip: str) -> str:
    salt = os.environ.get("HOPESVOICE_ADMIN_TOKEN", "") or "hopesvoice"
    return hmac.new(salt.encode(), ip.encode(), hashlib.sha256).hexdigest()[:16]


def _is_admin(request: Request) -> bool:
    admin = os.environ.get("HOPESVOICE_ADMIN_TOKEN", "").strip()
    header = request.headers.get("authorization", "")
    scheme, _, token = header.partition(" ")
    if not admin or scheme.lower() != "bearer" or not token.strip():
        return False
    return hmac.compare_digest(token.strip().encode(), admin.encode())


def actor_from(request: Request) -> Actor:
    raw = request.headers.get(INSTALL_HEADER, "").strip()
    install_id = raw if _INSTALL_RE.match(raw) else None
    seed = "legacy" if request.headers.get(SEED_HEADER, "").strip().lower() == "legacy" else "starter"
    return Actor(install_id=install_id, seed=seed, ip_hash=_ip_hash(client_ip(request)), admin=_is_admin(request))


async def reader(request: Request) -> Actor:
    actor = actor_from(request)
    current_actor.set(actor)
    return actor


async def writer(request: Request) -> Actor:
    """Writes need an install ID. Also applies the per-minute write limit."""
    actor = actor_from(request)
    if not actor.install_id:
        raise HTTPException(
            status_code=401,
            detail="Please update Hope's Voice to add or change buttons.",
        )
    current_actor.set(actor)
    _burst.check(actor)
    return actor


# ---------------------------------------------------------------------------
# Per-minute burst limit (in memory; one uvicorn process)
# ---------------------------------------------------------------------------


class _Burst:
    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._hits: dict[str, deque[float]] = defaultdict(deque)

    def reset(self) -> None:
        with self._lock:
            self._hits.clear()

    def check(self, actor: Actor) -> None:
        if actor.admin:
            return
        lim = limits()
        now = time.monotonic()
        keys = [(f"install:{actor.install_id}", lim["install_writes_per_minute"]), (f"ip:{actor.ip_hash}", lim["ip_writes_per_minute"])]
        with self._lock:
            for key, cap in keys:
                q = self._hits[key]
                while q and now - q[0] > 60:
                    q.popleft()
                if len(q) >= cap:
                    raise HTTPException(status_code=429, detail="Too many changes at once. Wait a minute and try again.")
            for key, _ in keys:
                self._hits[key].append(now)


_burst = _Burst()


# ---------------------------------------------------------------------------
# Daily usage counters
# ---------------------------------------------------------------------------


class Usage:
    def __init__(self, system_dir: Path) -> None:
        self.dir = system_dir / "usage"
        self._lock = threading.Lock()

    @staticmethod
    def today() -> str:
        return datetime.now(timezone.utc).strftime("%Y-%m-%d")

    def _path(self, day: str) -> Path:
        return self.dir / f"{day}.json"

    def load(self, day: str | None = None) -> dict[str, Any]:
        day = day or self.today()
        try:
            data = json.loads(self._path(day).read_text())
        except (OSError, ValueError):
            data = {}
        data.setdefault("date", day)
        data.setdefault("global", {})
        data.setdefault("installs", {})
        data.setdefault("ips", {})
        return data

    def _save(self, data: dict[str, Any]) -> None:
        self.dir.mkdir(parents=True, exist_ok=True)
        tmp = self._path(data["date"]).with_suffix(".tmp")
        tmp.write_text(json.dumps(data, indent=1, sort_keys=True) + "\n")
        os.replace(tmp, self._path(data["date"]))

    def count(self, counter: str, actor: Actor | None = None) -> None:
        with self._lock:
            data = self.load()
            g = data["global"]
            g[counter] = int(g.get(counter, 0)) + 1
            if actor is not None:
                if actor.install_id:
                    row = data["installs"].setdefault(actor.install_id, {})
                    row[counter] = int(row.get(counter, 0)) + 1
                row = data["ips"].setdefault(actor.ip_hash, {})
                row[counter] = int(row.get(counter, 0)) + 1
            self._save(data)

    def check_miss_allowed(self, kind: str, actor: Actor | None, global_used: int | None = None, global_cap: int | None = None) -> None:
        """Raise 429 before an xAI call when a daily cap is used up. kind is 'image' or 'tts'."""
        lim = limits()
        data = self.load()
        miss = f"{kind}_miss"

        def over(row: dict[str, Any], cap: int) -> bool:
            return int(row.get(miss, 0)) >= cap

        thing = "pictures" if kind == "image" else "voices"
        if global_cap is not None and global_used is not None and global_used >= global_cap:
            self.count("rate_limited", actor)
            raise HTTPException(status_code=429, detail=f"Too many new {thing} today. Try again tomorrow.")
        if kind == "tts" and over(data["global"], lim["global_tts_daily"]):
            self.count("rate_limited", actor)
            raise HTTPException(status_code=429, detail="Too many new voices today. Try again tomorrow.")
        if actor is None or actor.admin:
            return
        install_cap = lim[f"install_{kind}_daily"]
        ip_cap = lim[f"ip_{kind}_daily"]
        if actor.install_id and over(data["installs"].get(actor.install_id, {}), install_cap):
            self.count("rate_limited", actor)
            raise HTTPException(status_code=429, detail=f"This device made a lot of new {thing} today. Try again tomorrow.")
        if over(data["ips"].get(actor.ip_hash, {}), ip_cap):
            self.count("rate_limited", actor)
            raise HTTPException(status_code=429, detail=f"Too many new {thing} from this network today. Try again tomorrow.")

    def report(self, days: int) -> dict[str, Any]:
        days = max(1, min(days, 90))
        start = datetime.now(timezone.utc).date()
        out = []
        for i in range(days):
            day = (start - timedelta(days=i)).strftime("%Y-%m-%d")
            data = self.load(day)
            installs = data["installs"]
            top = sorted(
                installs.items(),
                key=lambda kv: -(int(kv[1].get("image_miss", 0)) + int(kv[1].get("tts_miss", 0))),
            )[:20]
            out.append(
                {
                    "date": day,
                    "global": {c: int(data["global"].get(c, 0)) for c in COUNTERS},
                    "installs_active": len(installs),
                    "ips_active": len(data["ips"]),
                    "top_installs": [{"install_id": k, **{c: int(v.get(c, 0)) for c in COUNTERS}} for k, v in top],
                }
            )
        return {"days": out, "limits": limits()}
