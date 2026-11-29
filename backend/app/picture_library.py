"""Shared picture library: look up by (word, hint) before spending an xAI image call.

Keyed by the word plus an optional meaning hint, so "can" (able to) and "can"
(soda can) stay distinct. Close matches (plurals, simple tenses, case,
whitespace) reuse a picture we already paid for. Rerolls are kept in history
so a caregiver can pick an earlier picture without generating again.
"""

from __future__ import annotations

import json
import re
import shutil
from pathlib import Path
from typing import Any

# Cheap inflection map for common AAC words. No NLP package, so this stays
# easy to run on a small server and on older devices that only talk to it.
_IRREGULAR: dict[str, str] = {
    "children": "child",
    "mice": "mouse",
    "feet": "foot",
    "teeth": "tooth",
    "men": "man",
    "women": "woman",
    "geese": "goose",
    "people": "person",
    "went": "go",
    "gone": "go",
    "ate": "eat",
    "eaten": "eat",
    "ran": "run",
    "came": "come",
    "saw": "see",
    "seen": "see",
    "did": "do",
    "done": "do",
    "had": "have",
    "has": "have",
    "made": "make",
    "said": "say",
    "took": "take",
    "taken": "take",
    "got": "get",
    "gotten": "get",
    "sat": "sit",
    "stood": "stand",
}


def normalize_word(word: str) -> str:
    return " ".join(word.strip().lower().split())


def library_key(word: str, hint: str | None) -> str:
    return f"{normalize_word(word)}|{(hint or '').strip()}"


def slugify_part(text: str) -> str:
    s = re.sub(r"[^a-z0-9]+", "-", text.strip().lower()).strip("-")
    return s or "card"


def entry_id(word: str, hint: str | None) -> str:
    base = slugify_part(word)
    if hint and hint.strip():
        suffix = slugify_part(hint)
        return f"{base}--{suffix}" if suffix else base
    return base


def stem_candidates(word: str) -> list[str]:
    """Conservative close-match forms: exact, irregulars, simple plural/tense endings."""
    w = normalize_word(word)
    out: list[str] = []

    def add(item: str) -> None:
        if item and item not in out:
            out.append(item)

    add(w)
    if w in _IRREGULAR:
        add(_IRREGULAR[w])
    # Short words (I, me, go, in) are too easy to stem badly; leave them exact.
    if len(w) <= 3:
        return out
    if w.endswith("ies") and len(w) > 4:
        add(w[:-3] + "y")
    if w.endswith(("sses", "shes", "ches", "xes", "zes")) and len(w) > 5:
        add(w[:-2])
    elif w.endswith("es") and len(w) > 4:
        add(w[:-2])
    if w.endswith("s") and not w.endswith("ss") and len(w) > 3:
        add(w[:-1])
    if w.endswith("ing") and len(w) > 5:
        stem = w[:-3]
        add(stem)
        add(stem + "e")
        if len(stem) >= 3 and stem[-1] == stem[-2]:
            add(stem[:-1])
    if w.endswith("ed") and len(w) > 4:
        stem = w[:-2]
        add(stem)
        add(stem + "e")
        if len(stem) >= 3 and stem[-1] == stem[-2]:
            add(stem[:-1])
    return out


def forms_overlap(a: str, b: str) -> bool:
    return bool(set(stem_candidates(a)) & set(stem_candidates(b)))


class PictureLibrary:
    """On-disk index of generated pictures, kept even if a board card is deleted."""

    def __init__(self, system_dir: Path, cards_dir: Path) -> None:
        self.system_dir = system_dir
        self.cards_dir = cards_dir
        self.index_path = system_dir / "picture-library.json"
        self.library_dir = system_dir / "library"

    def _load(self) -> dict[str, Any]:
        try:
            data = json.loads(self.index_path.read_text())
        except (OSError, ValueError):
            return {"entries": []}
        if not isinstance(data, dict) or not isinstance(data.get("entries"), list):
            return {"entries": []}
        return data

    def _save(self, data: dict[str, Any]) -> None:
        self.index_path.parent.mkdir(parents=True, exist_ok=True)
        tmp = self.index_path.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(data, indent=2) + "\n")
        tmp.replace(self.index_path)

    def _image_file(self, entry_id_value: str) -> Path:
        return self.library_dir / entry_id_value / "image.png"

    def image_path(self, entry: dict[str, Any]) -> Path | None:
        path = self._image_file(entry["id"])
        if path.is_file():
            return path
        # Older index rows may point at a card file that is still on disk.
        raw = entry.get("image")
        if raw:
            fallback = Path(raw)
            if not fallback.is_absolute():
                fallback = self.cards_dir / raw
            if fallback.is_file():
                return fallback
        return None

    def find_exact(self, word: str, hint: str | None) -> dict[str, Any] | None:
        key = library_key(word, hint)
        hint_n = (hint or "").strip()
        word_n = normalize_word(word)
        for entry in self._load()["entries"]:
            if entry.get("key") == key or (
                normalize_word(str(entry.get("word") or "")) == word_n
                and (entry.get("hint") or "").strip() == hint_n
            ):
                if self.image_path(entry) is not None:
                    return entry
        return None

    def find(self, word: str, hint: str | None) -> dict[str, Any] | None:
        """Exact (word, hint) first, then a close word with the same hint."""
        exact = self.find_exact(word, hint)
        if exact:
            return exact
        hint_n = (hint or "").strip()
        for entry in self._load()["entries"]:
            if (entry.get("hint") or "").strip() != hint_n:
                continue
            if not forms_overlap(word, str(entry.get("word") or "")):
                continue
            if self.image_path(entry) is not None:
                return entry
        return None

    def record(self, word: str, hint: str | None, image: Path, now: str) -> dict[str, Any]:
        """Copy `image` into the library under (word, hint), replacing the current file."""
        if not image.is_file():
            raise FileNotFoundError(str(image))
        ident = entry_id(word, hint)
        dest_dir = self.library_dir / ident
        dest_dir.mkdir(parents=True, exist_ok=True)
        dest = dest_dir / "image.png"
        if dest.exists() or dest.is_symlink():
            # Keep the previous library picture in this entry's history.
            self._archive_library_image(ident, dest)
        if image.resolve() != dest.resolve():
            shutil.copy2(image, dest)

        hint_n = (hint or "").strip() or None
        key = library_key(word, hint_n)
        data = self._load()
        found = False
        for entry in data["entries"]:
            if entry.get("id") == ident or entry.get("key") == key:
                entry.update(
                    {
                        "id": ident,
                        "key": key,
                        "word": normalize_word(word),
                        "hint": hint_n,
                        "image": f"{ident}/image.png",
                        "updated_at": now,
                    }
                )
                entry.setdefault("created_at", now)
                found = True
                break
        if not found:
            data["entries"].append(
                {
                    "id": ident,
                    "key": key,
                    "word": normalize_word(word),
                    "hint": hint_n,
                    "image": f"{ident}/image.png",
                    "created_at": now,
                }
            )
        self._save(data)
        return data["entries"][-1] if not found else next(
            e for e in data["entries"] if e.get("id") == ident or e.get("key") == key
        )

    def _archive_library_image(self, ident: str, current: Path) -> None:
        if not current.is_file():
            return
        hist = self.library_dir / ident / "history"
        hist.mkdir(parents=True, exist_ok=True)
        nums = [int(p.stem) for p in hist.glob("*.png") if p.stem.isdigit()]
        n = (max(nums) + 1) if nums else 1
        shutil.copy2(current, hist / f"{n:03d}.png")

    def seed_from_cards(self, now: str) -> int:
        """Index existing card pictures so a later request can reuse them."""
        if not self.cards_dir.is_dir():
            return 0
        added = 0
        for child in sorted(self.cards_dir.iterdir()):
            if not child.is_dir() or child.name.startswith("_"):
                continue
            image = child / "image.png"
            if not image.is_file():
                continue
            meta_path = child / "meta.json"
            word = child.name
            hint = None
            if meta_path.is_file():
                try:
                    meta = json.loads(meta_path.read_text())
                except (OSError, ValueError):
                    meta = {}
                word = str(meta.get("word") or word)
                hint = (meta.get("hint") or None)
                if hint:
                    hint = str(hint).strip() or None
            if self.find_exact(word, hint) is not None:
                continue
            self.record(word, hint, image, now)
            added += 1
        return added


def next_history_index(card_dir: Path) -> int:
    hist = card_dir / "history"
    if not hist.is_dir():
        return 1
    nums = [int(p.stem) for p in hist.glob("*.png") if p.stem.isdigit()]
    return (max(nums) + 1) if nums else 1


def archive_card_picture(card_dir: Path) -> Path | None:
    """Move the current picture into history (and image.prev.png) before replacing it."""
    image = card_dir / "image.png"
    if not image.is_file():
        return None
    hist = card_dir / "history"
    hist.mkdir(parents=True, exist_ok=True)
    prev = card_dir / "image.prev.png"
    if prev.is_file() and not any(hist.glob("*.png")):
        shutil.copy2(prev, hist / "001.png")
    n = next_history_index(card_dir)
    dest = hist / f"{n:03d}.png"
    shutil.copy2(image, dest)
    shutil.copy2(image, prev)
    return dest


def list_card_pictures(slug: str, card_dir: Path) -> list[dict[str, Any]]:
    """Previous revisions in history, then the current image.png."""
    pictures: list[dict[str, Any]] = []
    hist = card_dir / "history"
    if hist.is_dir():
        for path in sorted(
            (p for p in hist.glob("*.png") if p.stem.isdigit()),
            key=lambda p: int(p.stem),
        ):
            rev = int(path.stem)
            pictures.append(
                {
                    "revision": rev,
                    "url": f"/assets/{slug}/history/{path.name}",
                    "current": False,
                }
            )
    current_rev = (pictures[-1]["revision"] + 1) if pictures else 1
    if (card_dir / "image.png").is_file():
        pictures.append(
            {
                "revision": current_rev,
                "url": f"/assets/{slug}/image.png",
                "current": True,
            }
        )
    return pictures


def history_file(card_dir: Path, revision: int) -> Path | None:
    path = card_dir / "history" / f"{revision:03d}.png"
    if path.is_file():
        return path
    return None
