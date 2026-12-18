"""
AAC backend for Hope's Voice

Caregiver hits this service → xAI generates PECS image + TTS → assets stored
locally. The iPad app only plays local assets (no AI on device).

Pictures and voices live in one shared, read-only library (data/cards/<slug>/).
Each app install has its own board (folders + membership) in data/boards/<install>.json,
keyed by the anonymous X-Install-ID header. data/board.json is the frozen legacy board:
older app builds read it, and existing installs copy it once when they upgrade.
"""

from __future__ import annotations

import asyncio
import hashlib
import json
import os
import re
import shutil
import tempfile
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

import httpx
from fastapi import Depends, FastAPI, HTTPException, Query, Request, Response
from fastapi.responses import HTMLResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field

from app import guard
from app.blocklist import is_blocked
from app.guard import Actor
from app.http_cache import conditional_json
from app.image_trim import trim_and_pad_file
from app.pages import PRIVACY_HTML, SUPPORT_HTML
from app.picture_library import (
    PictureLibrary,
    list_card_pictures,
    next_history_index,
    normalize_word,
)
from app.sync import Principal, require
from app.sync import router as sync_router

# ---------------------------------------------------------------------------
# Paths & config
# ---------------------------------------------------------------------------

BACKEND_ROOT = Path(__file__).resolve().parent.parent
# Tests and local sandboxes can redirect generated assets with BESTWISHES_DATA_DIR.
_data_override = os.environ.get("BESTWISHES_DATA_DIR", "").strip()
DATA_ROOT = Path(_data_override).expanduser().resolve() if _data_override else BACKEND_ROOT / "data"
DATA_DIR = DATA_ROOT / "cards"
SYSTEM_DIR = DATA_ROOT / "system"
BOARD_PATH = DATA_ROOT / "board.json"
BOARDS_DIR = DATA_ROOT / "boards"
TTS_DIR = SYSTEM_DIR / "tts"
PUBLIC_CARDS_PATH = SYSTEM_DIR / "public-cards.json"
MIGRATION_FLAG = SYSTEM_DIR / "migration-per-install.json"

DATA_DIR.mkdir(parents=True, exist_ok=True)
SYSTEM_DIR.mkdir(parents=True, exist_ok=True)

FOLDER_IMAGE_URL = "/system/folder.png"

XAI_BASE = "https://api.x.ai/v1"
IMAGE_MODEL = "grok-imagine-image"
TTS_VOICE = "eve"
TTS_LANGUAGE = "en"

#: Seconds before the same card can get another new picture.
REGEN_COOLDOWN_SECONDS = int(os.environ.get("HOPESVOICE_REGEN_COOLDOWN_SECONDS", "20"))
#: New pictures allowed per UTC day (first pictures and rerolls share this budget).
REGEN_DAILY_CAP = int(os.environ.get("HOPESVOICE_IMAGE_DAILY_CAP") or os.environ.get("HOPESVOICE_REGEN_DAILY_CAP", "40"))

# PECS-style prompt: one clear concept, no text/letters in the image.
# The word label is rendered separately in the AAC app UI.
PECS_PROMPT_TEMPLATE = (
    "PECS AAC communication card symbol for a child: a simple, clear, "
    "photo-realistic icon of {word}. The subject fills about 85 percent of "
    "the frame, centered on a plain white background, with only a thin white "
    "margin. Tight crop, subject large in the frame. High contrast, easy to "
    "recognize at a glance, one single concept only. No text, no letters, no "
    "words, no labels, no watermark, no border frame, no collage, no multiple "
    "objects. Clean educational PECS-style symbol."
)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------


def load_xai_api_key() -> str:
    """Load XAI_API_KEY from env, falling back to credentials.env (never log it)."""
    key = os.environ.get("XAI_API_KEY", "").strip()
    if key:
        return key
    cred_path = Path.home() / ".config" / "xai" / "credentials.env"
    if cred_path.is_file():
        for line in cred_path.read_text().splitlines():
            line = line.strip()
            if line.startswith("XAI_API_KEY="):
                value = line.split("=", 1)[1].strip().strip('"').strip("'")
                if value:
                    os.environ["XAI_API_KEY"] = value
                    return value
    raise RuntimeError(
        "XAI_API_KEY not found. Set env or place it in ~/.config/xai/credentials.env"
    )


def slugify(word: str) -> str:
    s = word.strip().lower()
    s = re.sub(r"[^a-z0-9]+", "-", s)
    s = s.strip("-")
    return s or "card"


#: Longest meaning hint kept, so a hint can steer the picture but never replace the prompt.
HINT_MAX_CHARS = 80


def clean_hint(hint: str | None) -> str | None:
    """One line, single spaces, at most HINT_MAX_CHARS. Blank means no hint."""
    if not hint:
        return None
    text = " ".join(hint.split())[:HINT_MAX_CHARS].strip()
    return text or None


def pecs_prompt(word: str, hint: str | None = None) -> str:
    prompt = PECS_PROMPT_TEMPLATE.format(word=word.strip())
    hint = clean_hint(hint)
    if hint:
        # e.g. "can" + "able to": show the ability, not a tin can.
        prompt += (
            f" The word \"{word.strip()}\" here means: {hint}. Show that meaning only, "
            "not any other sense of the word."
        )
    return prompt


def meta_path(slug: str) -> Path:
    return DATA_DIR / slug / "meta.json"


def read_meta(slug: str) -> dict[str, Any] | None:
    p = meta_path(slug)
    if not p.is_file():
        return None
    return json.loads(p.read_text())


def write_meta(slug: str, meta: dict[str, Any]) -> None:
    p = meta_path(slug)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(meta, indent=2) + "\n")


def public_urls(slug: str) -> dict[str, str]:
    return {
        "image_url": f"/assets/{slug}/image.png",
        "audio_url": f"/assets/{slug}/audio.mp3",
    }


def utc_now() -> str:
    return datetime.now(UTC).isoformat()


def list_word_slugs() -> list[str]:
    if not DATA_DIR.is_dir():
        return []
    out: list[str] = []
    for child in sorted(DATA_DIR.iterdir()):
        if child.is_dir() and not child.name.startswith("_"):
            out.append(child.name)
    return out


def card_exists(slug: str) -> bool:
    return (DATA_DIR / slug).is_dir()


# ---------------------------------------------------------------------------
# Board persistence (folders + membership + root order)
# ---------------------------------------------------------------------------


def default_board() -> dict[str, Any]:
    return {
        "version": 1,
        "explicit": True,
        "folders": {},
        "card_folder": {},  # word_slug -> folder_slug | null omitted
        "root_order": [],
        "pictures": {},  # word_slug -> this board's chosen picture URL (default: library image)
        "seen_pictures": {},  # word_slug -> picture URLs this board already used
    }


#: The 36 core words a new install starts with, in on-screen order (rows of six).
#: Matches CoreWords.words in the iOS app.
STARTER_WORDS = [
    "I", "you", "want", "more", "go", "stop",
    "help", "like", "not", "it", "that", "here",
    "my", "me", "can", "do", "get", "look",
    "eat", "drink", "play", "put", "turn", "open",
    "big", "little", "good", "bad", "all", "done",
    "in", "on", "up", "down", "what", "where",
]


def atomic_write_json(path: Path, data: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".board-", suffix=".json", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w") as f:
            json.dump(data, f, indent=2)
            f.write("\n")
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def _read_board_file(path: Path) -> dict[str, Any] | None:
    if not path.is_file():
        return None
    try:
        data = json.loads(path.read_text())
    except (json.JSONDecodeError, OSError):
        return None
    if not isinstance(data, dict):
        return None
    data.setdefault("version", 1)
    data.setdefault("folders", {})
    data.setdefault("card_folder", {})
    data.setdefault("root_order", [])
    data.setdefault("pictures", {})
    data.setdefault("seen_pictures", {})
    return data


def board_path(install_id: str | None) -> Path:
    if not install_id:
        return BOARD_PATH
    return BOARDS_DIR / f"{install_id}.json"


def starter_board() -> dict[str, Any]:
    board = default_board()
    for word in STARTER_WORDS:
        slug = slugify(word)
        if (DATA_DIR / slug / "image.png").is_file() and slug not in board["root_order"]:
            board["root_order"].append(slug)
    return board


def legacy_board() -> dict[str, Any]:
    ensure_migrated()
    return _read_board_file(BOARD_PATH) or default_board()


def load_board(actor: Actor | None = None) -> dict[str, Any]:
    """This install's board. A first contact gets a copy of the legacy board (an existing
    install upgrading) or the starter board (a new install); it is saved on the first write."""
    ensure_migrated()
    install_id = actor.install_id if actor else None
    if not install_id:
        return legacy_board()
    board = _read_board_file(board_path(install_id))
    if board is not None:
        return board
    if actor is not None and actor.seed == "legacy":
        board = json.loads(json.dumps(legacy_board()))
        board["explicit"] = True
        board["seeded_from"] = "legacy"
        return board
    board = starter_board()
    board["seeded_from"] = "starter"
    return board


def save_board(board: dict[str, Any], actor: Actor | None = None) -> None:
    install_id = actor.install_id if actor else None
    if not install_id:
        raise HTTPException(status_code=401, detail="Please update Hope's Voice to add or change buttons.")
    atomic_write_json(board_path(install_id), board)


def _save_legacy_board(board: dict[str, Any]) -> None:
    atomic_write_json(BOARD_PATH, board)


def reconcile_board(board: dict[str, Any]) -> dict[str, Any]:
    """Keep root_order / membership consistent with the folders and library cards.

    Boards list their own buttons explicitly: a card in the shared library is on a board
    only when the board says so. (Before per-install boards, every card in the library
    showed on the one shared board; ``_legacy_reconcile`` keeps that for the migration.)
    """
    word_slugs = set(list_word_slugs())
    folders = board.get("folders") or {}
    card_folder = dict(board.get("card_folder") or {})
    root_order = list(board.get("root_order") or [])

    for slug, folder_id in list(card_folder.items()):
        if slug not in word_slugs or folder_id not in folders:
            card_folder.pop(slug, None)

    for fid, folder in folders.items():
        children = [c for c in (folder.get("children") or []) if c in word_slugs]
        for slug, parent in card_folder.items():
            if parent == fid and slug not in children:
                children.append(slug)
        folder["children"] = children
        for c in children:
            card_folder[c] = fid

    seen: set[str] = set()
    new_root: list[str] = []
    for s in root_order:
        if s in seen:
            continue
        if s in folders or (s in word_slugs and s not in card_folder):
            new_root.append(s)
            seen.add(s)
    for fid in folders:
        if fid not in seen:
            new_root.append(fid)
            seen.add(fid)

    board["folders"] = folders
    board["card_folder"] = card_folder
    board["root_order"] = new_root
    board.setdefault("pictures", {})
    board.setdefault("seen_pictures", {})
    board["explicit"] = True
    return board


def _legacy_reconcile(board: dict[str, Any]) -> dict[str, Any]:
    """The pre-migration rule: every library card without a folder sits on root."""
    word_slugs = set(list_word_slugs())
    card_folder = board.get("card_folder") or {}
    folders = board.get("folders") or {}
    in_folders = {c for f in folders.values() for c in (f.get("children") or [])} | set(card_folder)
    root = list(board.get("root_order") or [])
    for slug in sorted(word_slugs):
        if slug not in in_folders and slug not in root:
            root.append(slug)
    board["root_order"] = root
    return reconcile_board(board)


def ensure_migrated() -> None:
    """One-time move to per-install boards. Idempotent and cheap after the first run.

    - Freeze the legacy board's membership (it used to grow with every new library card).
    - Record which library cards existed before; those stay listed for everyone in GET /v1/cards.
    - Fill the voice cache from voices we already paid for.
    """
    if MIGRATION_FLAG.is_file():
        return
    SYSTEM_DIR.mkdir(parents=True, exist_ok=True)
    public = list_word_slugs()
    atomic_write_json(PUBLIC_CARDS_PATH, {"slugs": public})
    legacy = _read_board_file(BOARD_PATH)
    if legacy is not None and not legacy.get("explicit"):
        _save_legacy_board(_legacy_reconcile(legacy))
    seeded = seed_tts_cache()
    atomic_write_json(MIGRATION_FLAG, {"at": utc_now(), "public_cards": len(public), "tts_seeded": seeded})


def public_card_slugs() -> set[str]:
    try:
        return set(json.loads(PUBLIC_CARDS_PATH.read_text()).get("slugs") or [])
    except (OSError, ValueError):
        return set()


def ensure_seed_board() -> dict[str, Any]:
    """Legacy board only: seed the Food folder with juice + ice-cream if those cards exist."""
    ensure_migrated()
    board = _read_board_file(BOARD_PATH)
    fresh = board is None
    board = reconcile_board(board or default_board())
    changed = fresh

    food_slug = "food"
    if food_slug not in board["folders"]:
        board["folders"][food_slug] = {
            "name": "Food",
            "slug": food_slug,
            "kind": "folder",
            "image_url": FOLDER_IMAGE_URL,
            "created_at": utc_now(),
            "children": [],
        }
        board["root_order"] = [food_slug] + [s for s in board["root_order"] if s != food_slug]
        changed = True

    food = board["folders"][food_slug]
    for child in ("juice", "ice-cream"):
        if card_exists(child) and child not in food["children"] and child not in board["card_folder"]:
            board["card_folder"][child] = food_slug
            food["children"].append(child)
            board["root_order"] = [s for s in board["root_order"] if s != child]
            changed = True

    board = reconcile_board(board)
    if changed:
        _save_legacy_board(board)
    return board


def word_card_payload(
    slug: str, folder_id: str | None = None, board: dict[str, Any] | None = None
) -> dict[str, Any]:
    item = _library_card_payload(slug)
    item["folder_id"] = folder_id
    chosen = (board or {}).get("pictures", {}).get(slug)
    if chosen:
        item["image_url"] = chosen
    return item


def _library_card_payload(slug: str) -> dict[str, Any]:
    meta = read_meta(slug)
    if not meta:
        if not card_exists(slug):
            raise HTTPException(status_code=404, detail=f"card '{slug}' not found")
        meta = {"slug": slug, "word": slug}
        urls = public_urls(slug)
        meta.update(urls)
        img = DATA_DIR / slug / "image.png"
        aud = DATA_DIR / slug / "audio.mp3"
        if img.is_file():
            meta["image_path"] = str(img)
            meta["image_bytes"] = img.stat().st_size
        if aud.is_file():
            meta["audio_path"] = str(aud)
            meta["audio_bytes"] = aud.stat().st_size
    item = dict(meta)
    item["kind"] = "word"
    return item


def folder_stub(folder: dict[str, Any]) -> dict[str, Any]:
    return {
        "kind": "folder",
        "word": folder.get("name") or folder.get("slug"),
        "slug": folder["slug"],
        "name": folder.get("name") or folder.get("slug"),
        "image_url": folder.get("image_url") or FOLDER_IMAGE_URL,
        "folder_id": None,
        "children": list(folder.get("children") or []),
        "created_at": folder.get("created_at"),
    }


# ---------------------------------------------------------------------------
# xAI clients
# ---------------------------------------------------------------------------


async def generate_image(
    client: httpx.AsyncClient, word: str, dest: Path, hint: str | None = None
) -> dict[str, Any]:
    """Call xAI image generations; download PNG promptly to dest."""
    api_key = load_xai_api_key()
    prompt = pecs_prompt(word, hint)
    payload = {
        "model": IMAGE_MODEL,
        "prompt": prompt,
        "n": 1,
        "aspect_ratio": "1:1",
    }
    resp = await client.post(
        f"{XAI_BASE}/images/generations",
        headers={
            "Authorization": f"Bearer {api_key}",
            "Content-Type": "application/json",
        },
        json=payload,
        timeout=120.0,
    )
    if resp.status_code >= 400:
        # Redact any accidental key leakage; return status + body snippet only.
        body = resp.text[:500]
        raise HTTPException(
            status_code=502,
            detail=f"xAI image API error {resp.status_code}: {body}",
        )
    data = resp.json()
    items = data.get("data") or data.get("images") or []
    if not items:
        raise HTTPException(status_code=502, detail="xAI image API returned no images")
    first = items[0]
    # Prefer URL download; fall back to b64_json if present.
    url = first.get("url")
    b64 = first.get("b64_json")
    dest.parent.mkdir(parents=True, exist_ok=True)
    if url:
        img_resp = await client.get(url, timeout=60.0)
        if img_resp.status_code >= 400:
            raise HTTPException(
                status_code=502,
                detail=f"Failed to download image URL: HTTP {img_resp.status_code}",
            )
        dest.write_bytes(img_resp.content)
    elif b64:
        import base64

        dest.write_bytes(base64.b64decode(b64))
    else:
        raise HTTPException(status_code=502, detail="Image response missing url and b64_json")
    # Crop the common "tiny subject on a huge white square" framing, then
    # re-pad to a thin consistent margin so the symbol fills the card cell.
    trim_and_pad_file(dest)
    return {"bytes": dest.stat().st_size, "prompt": prompt, "model": IMAGE_MODEL}


def tts_spoken_text(word: str) -> str:
    """Text sent to server TTS. A lone pronoun I becomes 'eye' so TTS does not say 'capital I' (#136)."""
    stripped = word.strip()
    return "eye" if stripped == "I" else stripped


async def generate_tts(client: httpx.AsyncClient, word: str, dest: Path) -> dict[str, Any]:
    """Call xAI TTS; save MP3 to dest."""
    api_key = load_xai_api_key()
    payload = {
        "text": tts_spoken_text(word),
        "voice_id": TTS_VOICE,
        "language": TTS_LANGUAGE,
    }
    resp = await client.post(
        f"{XAI_BASE}/tts",
        headers={
            "Authorization": f"Bearer {api_key}",
            "Content-Type": "application/json",
        },
        json=payload,
        timeout=60.0,
    )
    if resp.status_code >= 400:
        body = resp.text[:500]
        raise HTTPException(
            status_code=502,
            detail=f"xAI TTS API error {resp.status_code}: {body}",
        )
    content_type = resp.headers.get("content-type", "")
    if "json" in content_type:
        # Some APIs return JSON with a URL; handle that.
        data = resp.json()
        url = data.get("url") or (data.get("audio") or {}).get("url")
        if url:
            audio_resp = await client.get(url, timeout=60.0)
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(audio_resp.content)
        else:
            raise HTTPException(status_code=502, detail="TTS JSON response missing audio url")
    else:
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(resp.content)
    return {"bytes": dest.stat().st_size, "voice_id": TTS_VOICE, "language": TTS_LANGUAGE}


# ---------------------------------------------------------------------------
# API models
# ---------------------------------------------------------------------------


class CreateCardRequest(BaseModel):
    word: str = Field(..., min_length=1, max_length=80, examples=["ice cream"])
    folder_id: str | None = Field(
        default=None,
        description="Parent folder slug, or null/omit for root",
    )
    hint: str | None = Field(
        default=None,
        max_length=200,
        description="Optional meaning for the picture, e.g. 'able to' for 'can'",
        examples=["able to"],
    )
    image_from: str | None = Field(
        default=None,
        max_length=120,
        description="Slug of an existing card whose picture a new card reuses (no image generation)",
        examples=["cookie"],
    )


class RegenerateImageRequest(BaseModel):
    hint: str | None = Field(
        default=None,
        max_length=200,
        description="Optional meaning for the new picture; omit to reuse the card's saved hint",
    )
    restore: int | None = Field(
        default=None,
        ge=1,
        description="Reuse a previous picture by revision number (no generation)",
    )


class CreateFolderRequest(BaseModel):
    name: str = Field(..., min_length=1, max_length=80, examples=["Food"])


class CardResponse(BaseModel):
    word: str
    slug: str
    image_path: str
    audio_path: str
    image_url: str
    audio_url: str
    created_at: str
    image_bytes: int | None = None
    audio_bytes: int | None = None
    kind: str = "word"
    folder_id: str | None = None


# ---------------------------------------------------------------------------
# App
# ---------------------------------------------------------------------------

_DOCS = os.environ.get("HOPESVOICE_ENABLE_DOCS", "").strip() == "1"

app = FastAPI(
    title="Hope's Voice API",
    description="Generate PECS-style card assets (image + spoken word) via xAI.",
    version="0.3.0",
    # The interactive API docs stay off in production; set HOPESVOICE_ENABLE_DOCS=1 locally.
    docs_url="/docs" if _DOCS else None,
    redoc_url="/redoc" if _DOCS else None,
    openapi_url="/openapi.json" if _DOCS else None,
)

usage = guard.Usage(SYSTEM_DIR)

#: One in-flight generation per key, so two devices adding "milk" at once pay once.
_gen_locks: dict[str, asyncio.Lock] = {}


def _lock_for(key: str) -> asyncio.Lock:
    lock = _gen_locks.get(key)
    if lock is None:
        lock = _gen_locks[key] = asyncio.Lock()
    return lock


@app.on_event("startup")
async def _startup_seed() -> None:
    ensure_migrated()
    ensure_seed_board()
    PictureLibrary(SYSTEM_DIR, DATA_DIR).seed_from_cards(utc_now())


@app.get("/health")
async def health() -> dict[str, bool]:
    return {"ok": True}


@app.get("/privacy", response_class=HTMLResponse, include_in_schema=False)
async def privacy_page() -> HTMLResponse:
    return HTMLResponse(PRIVACY_HTML)


@app.get("/support", response_class=HTMLResponse, include_in_schema=False)
async def support_page() -> HTMLResponse:
    return HTMLResponse(SUPPORT_HTML)


@app.get("/", include_in_schema=False)
async def root_page() -> HTMLResponse:
    return HTMLResponse(SUPPORT_HTML)


# ---------------------------------------------------------------------------
# Generation with a shared cache (images and voices)
# ---------------------------------------------------------------------------


def _check_text(word: str, hint: str | None, actor: Actor | None) -> None:
    if is_blocked(word, hint):
        usage.count("blocked", actor)
        raise HTTPException(status_code=422, detail="That word can't be made into a button. Try a different word.")


def tts_cache_path(text: str) -> Path:
    key = f"{normalize_word(tts_spoken_text(text))}|{TTS_VOICE}|{TTS_LANGUAGE}"
    return TTS_DIR / f"{hashlib.sha256(key.encode()).hexdigest()[:32]}.mp3"


def seed_tts_cache() -> int:
    """Index voices already made for library cards, so the same word is never voiced twice."""
    count = 0
    for slug in list_word_slugs():
        audio = DATA_DIR / slug / "audio.mp3"
        if not audio.is_file() or audio.stat().st_size == 0:
            continue
        meta = read_meta(slug) or {}
        if (meta.get("tts_voice") or TTS_VOICE) != TTS_VOICE:
            continue
        word_text = str(meta.get("word") or slug)
        if word_text.strip() == "I":
            continue
        dest = tts_cache_path(word_text)
        if not dest.is_file():
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(audio, dest)
            count += 1
    return count


def tts_would_miss(word: str) -> bool:
    return not tts_cache_path(word).is_file()


async def _generate_tts(client: httpx.AsyncClient, word: str, dest: Path) -> dict[str, Any]:
    """Voice for a word: from the shared cache when we have it, else one xAI call (cached)."""
    actor = guard.current_actor.get()
    cached = tts_cache_path(word)
    async with _lock_for(f"tts:{cached.name}"):
        if cached.is_file() and cached.stat().st_size > 0:
            dest.parent.mkdir(parents=True, exist_ok=True)
            if cached.resolve() != dest.resolve():
                shutil.copyfile(cached, dest)
            usage.count("tts_hit", actor)
            return {"bytes": dest.stat().st_size, "voice_id": TTS_VOICE, "language": TTS_LANGUAGE, "cached": True}
        usage.check_miss_allowed("tts", actor)
        info = await generate_tts(client, word, dest)
        _record_voice_spend()
        usage.count("tts_miss", actor)
        cached.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(dest, cached)
        info["cached"] = False
        return info


async def _generate_image(client: httpx.AsyncClient, word: str, dest: Path, hint: str | None) -> dict[str, Any]:
    """Pass the hint only when there is one, so plain words call generate_image as before."""
    if hint:
        return await generate_image(client, word, dest, hint=hint)
    return await generate_image(client, word, dest)


def _check_image_budget(actor: Actor | None) -> None:
    state = _load_spend()
    usage.check_miss_allowed("image", actor, global_used=state["images"], global_cap=REGEN_DAILY_CAP)


async def _generate_image_counted(client: httpx.AsyncClient, word: str, dest: Path, hint: str | None) -> dict[str, Any]:
    actor = guard.current_actor.get()
    _check_image_budget(actor)
    _take_regen_budget()
    info = await _generate_image(client, word, dest, hint)
    usage.count("image_miss", actor)
    return info


def _spend_path() -> Path:
    return SYSTEM_DIR / "spend.json"


def _legacy_regen_path() -> Path:
    return SYSTEM_DIR / "regen-counter.json"


def _load_spend() -> dict[str, Any]:
    today = datetime.now(UTC).strftime("%Y-%m-%d")
    state: dict[str, Any] = {}
    for path in (_spend_path(), _legacy_regen_path()):
        try:
            loaded = json.loads(path.read_text())
        except (OSError, ValueError):
            continue
        if loaded.get("date") == today:
            state = loaded
            break
    if state.get("date") != today:
        return {"date": today, "images": 0, "voices": 0}
    images = state.get("images")
    if images is None:
        images = state.get("count", 0)
    return {"date": today, "images": int(images or 0), "voices": int(state.get("voices") or 0)}


def _save_spend(state: dict[str, Any]) -> None:
    SYSTEM_DIR.mkdir(parents=True, exist_ok=True)
    payload = {
        "date": state["date"],
        "images": int(state.get("images") or 0),
        "voices": int(state.get("voices") or 0),
    }
    _spend_path().write_text(json.dumps(payload) + "\n")
    # Keep the older counter file in sync for any ops that still read it.
    _legacy_regen_path().write_text(
        json.dumps({"date": payload["date"], "count": payload["images"]}) + "\n"
    )


def _take_regen_budget() -> None:
    """Count one new picture against today's cap, or raise 429."""
    state = _load_spend()
    if state["images"] >= REGEN_DAILY_CAP:
        raise HTTPException(status_code=429, detail="Too many new pictures today. Try again tomorrow.")
    state["images"] += 1
    _save_spend(state)


def _record_voice_spend() -> None:
    state = _load_spend()
    state["voices"] += 1
    _save_spend(state)


def _regen_counter_path() -> Path:
    """Compatibility alias used by older tests and ops scripts."""
    return _legacy_regen_path()


def card_slug_for(word: str, hint: str | None) -> str:
    """Reuse the word slug unless that card already has a different meaning."""
    base = slugify(word)
    if hint is None:
        return base
    image = DATA_DIR / base / "image.png"
    if not card_exists(base) or not image.is_file():
        return base
    existing = clean_hint((read_meta(base) or {}).get("hint"))
    if existing == hint:
        return base
    suffix = slugify(hint)
    return f"{base}--{suffix}" if suffix else base


async def get_or_create_picture(
    client: httpx.AsyncClient, word: str, dest: Path, hint: str | None
) -> dict[str, Any]:
    """Return a picture from the library when we already have one; otherwise generate once."""
    actor = guard.current_actor.get()
    async with _lock_for(f"img:{normalize_word(word)}|{hint or ''}"):
        lib = PictureLibrary(SYSTEM_DIR, DATA_DIR)
        hit = lib.find(word, hint)
        if hit is not None:
            src = lib.image_path(hit)
            if src is not None:
                dest.parent.mkdir(parents=True, exist_ok=True)
                if src.resolve() != dest.resolve():
                    shutil.copyfile(src, dest)
                same = normalize_word(str(hit.get("word") or "")) == normalize_word(word) and (
                    (hit.get("hint") or "") == (hint or "")
                )
                tag = f"library:{hit['id']}" if same else f"close:{hit['id']}"
                usage.count("image_hit", actor)
                return {
                    "bytes": dest.stat().st_size,
                    "model": tag,
                    "prompt": None,
                    "reused": True,
                }
        img_info = await _generate_image_counted(client, word, dest, hint)
        lib.record(word, hint, dest, utc_now())
        img_info["reused"] = False
        return img_info


def _card_response(slug: str, meta: dict[str, Any], folder_id: str | None, board: dict[str, Any] | None = None) -> CardResponse:
    image_url = (board or {}).get("pictures", {}).get(slug) or meta["image_url"]
    return CardResponse(
        word=meta.get("word") or slug,
        slug=slug,
        image_path=meta["image_path"],
        audio_path=meta["audio_path"],
        image_url=image_url,
        audio_url=meta["audio_url"],
        created_at=meta["created_at"],
        image_bytes=meta.get("image_bytes"),
        audio_bytes=meta.get("audio_bytes"),
        kind="word",
        folder_id=folder_id,
    )


# ---------------------------------------------------------------------------
# Board (per install)
# ---------------------------------------------------------------------------


@app.get("/v1/board")
async def get_board(
    request: Request,
    folder_id: str | None = Query(
        default=None,
        description="If set, return children of that folder; else root items",
    ),
    actor: Actor = Depends(guard.reader),
) -> Response:
    """Board JSON with an ETag. Send `If-None-Match` to get `304` when nothing changed."""
    board = reconcile_board(load_board(actor))
    folders = board["folders"]
    card_folder = board["card_folder"]

    if folder_id is not None:
        if folder_id not in folders:
            raise HTTPException(status_code=404, detail=f"folder '{folder_id}' not found")
        items: list[dict[str, Any]] = []
        for child_slug in folders[folder_id].get("children") or []:
            if card_exists(child_slug):
                items.append(word_card_payload(child_slug, folder_id=folder_id, board=board))
        return conditional_json(request, {"items": items, "folder_id": folder_id, "count": len(items)})

    items = []
    for slug in board["root_order"]:
        if slug in folders:
            items.append(folder_stub(folders[slug]))
        elif card_exists(slug):
            items.append(word_card_payload(slug, folder_id=card_folder.get(slug), board=board))
    return conditional_json(request, {"items": items, "folder_id": None, "count": len(items)})


@app.post("/v1/folders")
async def create_folder(body: CreateFolderRequest, actor: Actor = Depends(guard.writer)) -> dict[str, Any]:
    name = body.name.strip()
    if not name:
        raise HTTPException(status_code=400, detail="name is required")
    slug = slugify(name)
    board = reconcile_board(load_board(actor))
    if _on_board(board, slug):
        raise HTTPException(
            status_code=409,
            detail=f"a word card with slug '{slug}' already exists",
        )
    if slug in board["folders"]:
        # Idempotent: return existing
        return folder_stub(board["folders"][slug])

    folder = {
        "name": name,
        "slug": slug,
        "kind": "folder",
        "image_url": FOLDER_IMAGE_URL,
        "created_at": utc_now(),
        "children": [],
    }
    board["folders"][slug] = folder
    if slug not in board["root_order"]:
        board["root_order"].append(slug)
    save_board(board, actor)
    return folder_stub(folder)


@app.delete("/v1/folders/{slug}")
async def delete_folder(slug: str, actor: Actor = Depends(guard.writer)) -> dict[str, Any]:
    board = reconcile_board(load_board(actor))
    if slug not in board["folders"]:
        raise HTTPException(status_code=404, detail=f"folder '{slug}' not found")

    folder = board["folders"].pop(slug)
    children = list(folder.get("children") or [])

    # Move children to root (prefer)
    for child in children:
        board["card_folder"].pop(child, None)
        if child not in board["root_order"] and card_exists(child):
            board["root_order"].append(child)

    board["root_order"] = [s for s in board["root_order"] if s != slug]
    board = reconcile_board(board)
    save_board(board, actor)
    return {
        "ok": True,
        "deleted": slug,
        "moved_to_root": [c for c in children if card_exists(c)],
    }


def _set_card_folder(board: dict[str, Any], slug: str, folder_id: str | None) -> None:
    """Assign word card to folder or root; update children lists."""
    prev = board["card_folder"].get(slug)
    if prev and prev in board["folders"]:
        kids = board["folders"][prev].get("children") or []
        board["folders"][prev]["children"] = [c for c in kids if c != slug]

    if folder_id:
        if folder_id not in board["folders"]:
            raise HTTPException(status_code=404, detail=f"folder '{folder_id}' not found")
        board["card_folder"][slug] = folder_id
        kids = board["folders"][folder_id].setdefault("children", [])
        if slug not in kids:
            kids.append(slug)
        board["root_order"] = [s for s in board["root_order"] if s != slug]
    else:
        board["card_folder"].pop(slug, None)
        if slug not in board["root_order"]:
            board["root_order"].append(slug)


def _on_board(board: dict[str, Any], slug: str) -> bool:
    return slug in board["card_folder"] or (slug in board["root_order"] and slug not in board["folders"])


@app.post("/v1/cards", response_model=CardResponse)
async def create_card(body: CreateCardRequest, actor: Actor = Depends(guard.writer)) -> CardResponse:
    word = body.word.strip()
    if not word:
        raise HTTPException(status_code=400, detail="word is required")
    hint = clean_hint(body.hint)
    _check_text(word, hint, actor)
    slug = card_slug_for(word, hint)
    folder_id = body.folder_id.strip() if body.folder_id else None
    if folder_id == "":
        folder_id = None

    board = reconcile_board(load_board(actor))
    if folder_id and folder_id not in board["folders"]:
        raise HTTPException(status_code=404, detail=f"folder '{folder_id}' not found")
    if slug in board["folders"]:
        raise HTTPException(
            status_code=409,
            detail=f"slug '{slug}' is already a folder",
        )

    card_dir = DATA_DIR / slug
    image_file = card_dir / "image.png"
    audio_file = card_dir / "audio.mp3"

    # Existing library card with a picture: never re-spend an image call. If only the
    # voice is missing, make (or reuse) the voice and leave the picture alone.
    if card_exists(slug) and image_file.is_file():
        usage.count("image_hit", actor)
        meta = read_meta(slug) or {}
        urls = public_urls(slug)
        if not audio_file.is_file():
            async with httpx.AsyncClient() as client:
                tts_info = await _generate_tts(client, word, audio_file)
            meta["audio_bytes"] = tts_info["bytes"]
            meta["tts_voice"] = tts_info["voice_id"]
        else:
            usage.count("tts_hit", actor)
        meta.setdefault("word", word)
        meta.setdefault("slug", slug)
        meta.setdefault("image_path", str(image_file))
        meta.setdefault("audio_path", str(audio_file))
        meta.setdefault("image_url", urls["image_url"])
        meta.setdefault("audio_url", urls["audio_url"])
        meta.setdefault("created_at", utc_now())
        if hint and "hint" not in meta:
            meta["hint"] = hint
        write_meta(slug, meta)
        _set_card_folder(board, slug, folder_id)
        board = reconcile_board(board)
        save_board(board, actor)
        return _card_response(slug, meta, folder_id, board)

    source_image: Path | None = None
    if body.image_from:
        source = slugify(body.image_from.strip())
        candidate = DATA_DIR / source / "image.png"
        if not source or not candidate.is_file():
            raise HTTPException(status_code=404, detail=f"no picture for '{body.image_from}'")
        source_image = candidate

    # Check both budgets before spending anything, so a refused voice never strands a paid picture.
    if tts_would_miss(word):
        usage.check_miss_allowed("tts", actor)

    async with httpx.AsyncClient() as client:
        if source_image is not None:
            # Reuse a picture we already have: copy it, and only make the voice.
            card_dir.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source_image, image_file)
            usage.count("image_hit", actor)
            img_info = {
                "bytes": image_file.stat().st_size,
                "model": f"copy:{source_image.parent.name}",
                "prompt": None,
            }
        else:
            img_info = await get_or_create_picture(client, word, image_file, hint)
        tts_info = await _generate_tts(client, word, audio_file)

    now = utc_now()
    urls = public_urls(slug)
    meta = {
        "word": word,
        "slug": slug,
        "image_path": str(image_file),
        "audio_path": str(audio_file),
        "image_url": urls["image_url"],
        "audio_url": urls["audio_url"],
        "created_at": now,
        "image_bytes": img_info["bytes"],
        "audio_bytes": tts_info["bytes"],
        "image_model": img_info["model"],
        "tts_voice": tts_info["voice_id"],
        "prompt": img_info["prompt"],
    }
    if hint:
        meta["hint"] = hint
    write_meta(slug, meta)

    _set_card_folder(board, slug, folder_id)
    board = reconcile_board(board)
    save_board(board, actor)
    return _card_response(slug, meta, folder_id, board)


# ---------------------------------------------------------------------------
# Pictures: choose, restore, or make a new one — per board; the library stays read-only
# ---------------------------------------------------------------------------


@app.get("/v1/ops/spend")
async def get_spend() -> dict[str, Any]:
    """UTC-day image and voice counts, for ops. Does not include API keys or card text."""
    state = _load_spend()
    cap = REGEN_DAILY_CAP
    return {
        "date": state["date"],
        "images": state["images"],
        "voices": state["voices"],
        "image_cap": cap,
        "images_remaining": max(0, cap - state["images"]),
    }


@app.get("/v1/admin/usage")
async def admin_usage(days: int = Query(default=7, ge=1, le=90), _: Principal = Depends(require("admin"))) -> dict[str, Any]:
    """Per-day xAI image and voice calls (misses) and cache hits: global and per install. Admin token only."""
    report = usage.report(days)
    state = _load_spend()
    report["today_spend"] = {"images": state["images"], "voices": state["voices"], "image_cap": REGEN_DAILY_CAP}
    return report


def _board_pictures(slug: str, card_dir: Path, board: dict[str, Any]) -> list[dict[str, Any]]:
    pictures = list_card_pictures(slug, card_dir)
    chosen = board.get("pictures", {}).get(slug)
    if chosen and any(p["url"] == chosen for p in pictures):
        for p in pictures:
            p["current"] = p["url"] == chosen
    return pictures


@app.get("/v1/cards/{slug}/pictures")
async def list_pictures(slug: str, actor: Actor = Depends(guard.reader)) -> dict[str, Any]:
    """Every saved picture for this card, so a caregiver can pick one already paid for."""
    meta = read_meta(slug)
    card_dir = DATA_DIR / slug
    if not meta or not card_dir.is_dir():
        raise HTTPException(status_code=404, detail=f"card '{slug}' not found")
    pictures = _board_pictures(slug, card_dir, load_board(actor))
    return {"slug": slug, "pictures": pictures, "count": len(pictures)}


def _choose_picture(board: dict[str, Any], slug: str, url: str) -> None:
    library_url = public_urls(slug)["image_url"]
    if url == library_url:
        board["pictures"].pop(slug, None)
    else:
        board["pictures"][slug] = url
    seen = board["seen_pictures"].setdefault(slug, [])
    if url not in seen:
        seen.append(url)


@app.post("/v1/cards/{slug}/image", response_model=CardResponse)
async def regenerate_card_image(
    slug: str, body: RegenerateImageRequest | None = None, actor: Actor = Depends(guard.writer)
) -> CardResponse:
    """Give this board a different picture for one of its buttons, or restore an earlier one.

    The shared library picture is never replaced. A new picture first reuses one that
    another reroll already paid for (that this board hasn't used yet); only when there is
    none does it call xAI. New pictures go into the card's ``history/`` so others can reuse them.
    """
    meta = read_meta(slug)
    card_dir = DATA_DIR / slug
    if not meta or not card_dir.is_dir():
        raise HTTPException(status_code=404, detail=f"card '{slug}' not found")
    board = reconcile_board(load_board(actor))
    if not _on_board(board, slug):
        raise HTTPException(status_code=404, detail=f"card '{slug}' is not on this board")
    meta.setdefault("audio_path", str(card_dir / "audio.mp3"))
    meta.setdefault("audio_url", public_urls(slug)["audio_url"])
    meta.setdefault("image_path", str(card_dir / "image.png"))
    meta.setdefault("image_url", public_urls(slug)["image_url"])
    meta.setdefault("created_at", utc_now())
    folder_id = board["card_folder"].get(slug)

    pictures = list_card_pictures(slug, card_dir)
    current_url = board["pictures"].get(slug) or public_urls(slug)["image_url"]

    restore = body.restore if body else None
    if restore is not None:
        match = next((p for p in pictures if p["revision"] == restore), None)
        if match is None:
            raise HTTPException(status_code=404, detail=f"no picture revision {restore}")
        _choose_picture(board, slug, match["url"])
        usage.count("image_hit", actor)
        save_board(board, actor)
        return _card_response(slug, meta, folder_id, board)

    last = board.setdefault("regenerated_at", {}).get(slug)
    if last:
        try:
            elapsed = (datetime.now(UTC) - datetime.fromisoformat(last.replace("Z", "+00:00"))).total_seconds()
        except ValueError:
            elapsed = REGEN_COOLDOWN_SECONDS
        if elapsed < REGEN_COOLDOWN_SECONDS:
            raise HTTPException(status_code=429, detail="That button just got a new picture. Wait a moment.")

    word = meta.get("word") or slug
    new_hint = clean_hint(body.hint if body else None)
    _check_text(word, new_hint, actor)
    seen = set(board["seen_pictures"].get(slug) or []) | {current_url, public_urls(slug)["image_url"]}

    # Reuse a picture someone already paid for, unless the caregiver gave a new meaning.
    if not new_hint:
        unused = [p for p in pictures if p["url"] not in seen]
        if unused:
            _choose_picture(board, slug, unused[-1]["url"])
            board["regenerated_at"][slug] = utc_now()
            usage.count("image_hit", actor)
            save_board(board, actor)
            return _card_response(slug, meta, folder_id, board)

    hint = new_hint or meta.get("hint")
    hist = card_dir / "history"
    async with _lock_for(f"reroll:{slug}"):
        hist.mkdir(parents=True, exist_ok=True)
        fresh = hist / f".new-{os.getpid()}-{datetime.now(UTC).timestamp():.6f}.png"
        async with httpx.AsyncClient() as client:
            await _generate_image_counted(client, word, fresh, hint)
        dest = hist / f"{next_history_index(card_dir):03d}.png"
        os.replace(fresh, dest)
    url = f"/assets/{slug}/history/{dest.name}"
    _choose_picture(board, slug, url)
    board["regenerated_at"][slug] = utc_now()
    save_board(board, actor)
    return _card_response(slug, meta, folder_id, board)


@app.get("/v1/cards")
async def list_cards(request: Request, actor: Actor = Depends(guard.reader)) -> Response:
    """Flat list of word cards: the public starter library plus this board's own buttons.

    Words another family added are not listed (their pictures are reused silently when you
    type the same word).
    """
    board = reconcile_board(load_board(actor))
    card_folder = board.get("card_folder") or {}
    visible = public_card_slugs() | set(card_folder) | {s for s in board["root_order"] if s not in board["folders"]}
    cards: list[dict[str, Any]] = []
    for slug in sorted(visible):
        if not card_exists(slug):
            continue
        cards.append(word_card_payload(slug, folder_id=card_folder.get(slug), board=board))
    return conditional_json(request, {"cards": cards, "count": len(cards)})


@app.get("/v1/cards/{slug}")
async def get_card(slug: str, actor: Actor = Depends(guard.reader)) -> dict[str, Any]:
    board = reconcile_board(load_board(actor))
    if slug in board["folders"]:
        return folder_stub(board["folders"][slug])
    folder_id = board["card_folder"].get(slug)
    return word_card_payload(slug, folder_id=folder_id, board=board)


@app.delete("/v1/cards/{slug}")
async def delete_card(slug: str, actor: Actor = Depends(guard.writer)) -> dict[str, Any]:
    """Take a button off this board. The shared library picture and voice are kept."""
    board = reconcile_board(load_board(actor))
    if slug in board["folders"]:
        raise HTTPException(
            status_code=400,
            detail=f"'{slug}' is a folder; use DELETE /v1/folders/{slug}",
        )
    if not card_exists(slug) or not _on_board(board, slug):
        raise HTTPException(status_code=404, detail=f"card '{slug}' not found")

    prev = board["card_folder"].pop(slug, None)
    if prev and prev in board["folders"]:
        kids = board["folders"][prev].get("children") or []
        board["folders"][prev]["children"] = [c for c in kids if c != slug]
    board["root_order"] = [s for s in board["root_order"] if s != slug]
    board["pictures"].pop(slug, None)
    save_board(reconcile_board(board), actor)
    return {"ok": True, "deleted": slug}


app.include_router(sync_router)

# Static assets: /assets/<slug>/image.png etc.
app.mount("/assets", StaticFiles(directory=str(DATA_DIR)), name="assets")
app.mount("/system", StaticFiles(directory=str(SYSTEM_DIR)), name="system")
