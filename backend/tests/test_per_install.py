"""Per-install boards, write auth, shared read-only cache, limits, usage, and public pages."""

from __future__ import annotations

import json
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from app import main as app_main

A = "install-aaaa-0000-0000-000000000001"
B = "install-bbbb-0000-0000-000000000002"


def _client(install: str | None, seed: str | None = None, ip: str = "203.0.113.7", token: str | None = None) -> TestClient:
    headers = {"CF-Connecting-IP": ip}
    if install:
        headers["X-Install-ID"] = install
    if seed:
        headers["X-Board-Seed"] = seed
    if token:
        headers["Authorization"] = f"Bearer {token}"
    return TestClient(app_main.app, headers=headers)


@pytest.fixture
def counting_xai(monkeypatch):
    calls = {"image": [], "tts": []}

    async def fake_image(client, word: str, dest: Path, hint=None):
        calls["image"].append((word, hint))
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(b"\x89PNG\r\n\x1a\n" + f"img:{word}:{hint}:{len(calls['image'])}".encode())
        return {"bytes": dest.stat().st_size, "prompt": f"p {word}", "model": "mock-image"}

    async def fake_tts(client, word: str, dest: Path):
        calls["tts"].append(word)
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(b"ID3" + f"tts:{word}".encode())
        return {"bytes": dest.stat().st_size, "voice_id": "eve"}

    monkeypatch.setattr(app_main, "generate_image", fake_image)
    monkeypatch.setattr(app_main, "generate_tts", fake_tts)
    monkeypatch.setattr(app_main, "REGEN_COOLDOWN_SECONDS", 0)
    return calls


def _slugs(client: TestClient, folder: str | None = None) -> list[str]:
    params = {"folder_id": folder} if folder else None
    return [i["slug"] for i in client.get("/v1/board", params=params).json()["items"]]


def _make_library_card(slug: str, word: str | None = None) -> None:
    d = app_main.DATA_DIR / slug
    d.mkdir(parents=True, exist_ok=True)
    (d / "image.png").write_bytes(b"\x89PNG\r\n\x1a\n" + slug.encode())
    (d / "audio.mp3").write_bytes(b"ID3" + slug.encode())
    app_main.write_meta(
        slug,
        {
            "word": word or slug,
            "slug": slug,
            "image_path": str(d / "image.png"),
            "audio_path": str(d / "audio.mp3"),
            "image_url": f"/assets/{slug}/image.png",
            "audio_url": f"/assets/{slug}/audio.mp3",
            "created_at": "2026-11-01T00:00:00+00:00",
            "tts_voice": "eve",
        },
    )


def _write_legacy(board: dict) -> None:
    (app_main.DATA_ROOT / "board.json").write_text(json.dumps(board))


# ---------------------------------------------------------------------------
# Write auth
# ---------------------------------------------------------------------------


def test_writes_without_install_id_are_refused(counting_xai):
    anon = _client(None)
    for method, path, body in [
        ("post", "/v1/cards", {"word": "juice"}),
        ("post", "/v1/folders", {"name": "Food"}),
        ("delete", "/v1/cards/juice", None),
        ("delete", "/v1/folders/food", None),
        ("post", "/v1/cards/juice/image", None),
    ]:
        resp = getattr(anon, method)(path, json=body) if body is not None else getattr(anon, method)(path)
        assert resp.status_code == 401, (method, path, resp.text)
    assert counting_xai == {"image": [], "tts": []}
    assert _client("short").post("/v1/cards", json={"word": "juice"}).status_code == 401, "malformed ids are refused"


def test_reads_without_install_id_get_the_legacy_board():
    _make_library_card("milk")
    _write_legacy({"folders": {}, "card_folder": {}, "root_order": ["milk"], "explicit": True})
    assert _slugs(_client(None)) == ["milk"]


# ---------------------------------------------------------------------------
# Migration and seeding
# ---------------------------------------------------------------------------


def test_upgrading_install_copies_the_legacy_board_and_new_install_gets_starter(counting_xai):
    for slug in ("i", "want", "more", "milk", "mommy"):
        _make_library_card(slug, "I" if slug == "i" else slug)
    # Old-style legacy board: library cards without a folder show on root implicitly.
    _write_legacy({"folders": {"food": {"name": "Food", "slug": "food", "children": ["milk"]}}, "card_folder": {"milk": "food"}, "root_order": ["food", "mommy"]})

    legacy_install = _client(A, seed="legacy")
    before = _slugs(_client(None))
    assert set(before) == {"food", "mommy", "i", "more", "want"}
    assert _slugs(legacy_install) == before
    assert _slugs(legacy_install, "food") == ["milk"]

    fresh = _client(B)
    assert _slugs(fresh) == ["i", "want", "more"], "starter = core words that exist, in core order"

    # The legacy install's edits are its own.
    assert legacy_install.delete("/v1/cards/mommy").status_code == 200
    assert legacy_install.post("/v1/cards", json={"word": "bubbles"}).status_code == 200
    assert "mommy" not in _slugs(legacy_install) and "bubbles" in _slugs(legacy_install)
    assert "mommy" in _slugs(_client(None)) and "bubbles" not in _slugs(_client(None)), "legacy board is frozen"
    assert "bubbles" not in _slugs(fresh), "a new library card never appears on other boards"
    # Seed header is ignored once the board exists.
    assert _slugs(_client(A)) == _slugs(legacy_install)


def test_migration_is_idempotent_and_freezes_legacy(counting_xai):
    _make_library_card("go")
    _write_legacy({"folders": {}, "card_folder": {}, "root_order": []})
    assert _slugs(_client(None)) == ["go"]
    _make_library_card("newword")  # appears after migration
    assert _slugs(_client(None)) == ["go"]
    saved = json.loads((app_main.DATA_ROOT / "board.json").read_text())
    assert saved["explicit"] is True and saved["root_order"] == ["go"]


# ---------------------------------------------------------------------------
# Shared cache: no second xAI call for the same word, across installs
# ---------------------------------------------------------------------------


def test_second_identical_request_from_another_install_is_a_cache_hit(counting_xai):
    assert _client(A).post("/v1/cards", json={"word": "Pancakes"}).status_code == 200
    assert len(counting_xai["image"]) == 1 and len(counting_xai["tts"]) == 1
    resp = _client(B, ip="198.51.100.2").post("/v1/cards", json={"word": "pancakes"})
    assert resp.status_code == 200, resp.text
    assert len(counting_xai["image"]) == 1 and len(counting_xai["tts"]) == 1, "no new xAI call"
    assert "pancakes" in _slugs(_client(B))


def test_same_word_new_meaning_reuses_the_cached_voice(counting_xai):
    a = _client(A)
    assert a.post("/v1/cards", json={"word": "can", "hint": "able to"}).status_code == 200
    assert a.post("/v1/cards", json={"word": "can", "hint": "soda can"}).status_code == 200
    assert len(counting_xai["image"]) == 2
    assert counting_xai["tts"] == ["can"], "one voice for one word"


def test_voice_cache_seeded_from_existing_library_audio(counting_xai):
    _make_library_card("water")
    (app_main.DATA_ROOT / "board.json").write_text("{}")
    _client(None).get("/v1/board")  # triggers migration
    # "water" with a meaning is a new picture but the voice we already have.
    assert _client(A).post("/v1/cards", json={"word": "water", "hint": "to drink"}).status_code == 200
    assert counting_xai["tts"] == []


def test_reroll_is_per_board_and_reuses_pictures_already_paid_for(counting_xai):
    a, b = _client(A), _client(B, ip="198.51.100.2")
    assert a.post("/v1/cards", json={"word": "dog"}).status_code == 200
    assert b.post("/v1/cards", json={"word": "dog"}).status_code == 200
    library = a.get("/assets/dog/image.png").content

    first = a.post("/v1/cards/dog/image")
    assert first.status_code == 200 and len(counting_xai["image"]) == 2
    assert a.get("/assets/dog/image.png").content == library
    b_item = next(i for i in b.get("/v1/board").json()["items"] if i["slug"] == "dog")
    assert b_item["image_url"] == "/assets/dog/image.png", "A's new picture never changes B's board"

    second = b.post("/v1/cards/dog/image")
    assert second.status_code == 200
    assert len(counting_xai["image"]) == 2, "B's reroll reuses A's paid picture"
    assert second.json()["image_url"] == first.json()["image_url"]

    third = b.post("/v1/cards/dog/image")
    assert third.status_code == 200 and len(counting_xai["image"]) == 3, "nothing unseen left: generate"


def test_reroll_needs_the_card_on_this_board(counting_xai):
    assert _client(A).post("/v1/cards", json={"word": "dog"}).status_code == 200
    assert _client(B).post("/v1/cards/dog/image").status_code == 404


def test_other_installs_words_are_not_listed(counting_xai):
    _make_library_card("more")
    _client(None).get("/v1/board")  # migration marks "more" public
    assert _client(A).post("/v1/cards", json={"word": "Grandpa Joe"}).status_code == 200
    listed_b = {c["slug"] for c in _client(B).get("/v1/cards").json()["cards"]}
    listed_a = {c["slug"] for c in _client(A).get("/v1/cards").json()["cards"]}
    assert "more" in listed_b and "grandpa-joe" not in listed_b
    assert "grandpa-joe" in listed_a


# ---------------------------------------------------------------------------
# Blocklist and limits
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("word,hint", [("fuck", None), ("F.U.C.K", None), ("cat", "naked"), ("sh1t", None), ("kill yourself", None)])
def test_blocked_words_never_reach_xai(counting_xai, word, hint):
    resp = _client(A).post("/v1/cards", json={"word": word, "hint": hint})
    assert resp.status_code == 422
    assert counting_xai == {"image": [], "tts": []}


@pytest.mark.parametrize("word", ["hate", "kill", "butt", "scared", "Scunthorpe", "class", "peanut", "pee", "poop", "Dick's car"[:4] + "ens"])
def test_ordinary_words_are_allowed(word):
    from app.blocklist import is_blocked

    assert not is_blocked(word)


def test_per_install_daily_image_cap(counting_xai, monkeypatch):
    monkeypatch.setenv("HOPESVOICE_INSTALL_IMAGE_DAILY_CAP", "2")
    a = _client(A)
    assert a.post("/v1/cards", json={"word": "one"}).status_code == 200
    assert a.post("/v1/cards", json={"word": "two"}).status_code == 200
    capped = a.post("/v1/cards", json={"word": "three"})
    assert capped.status_code == 429 and "device" in capped.json()["detail"]
    assert len(counting_xai["image"]) == 2
    # Cache hits are free even over the cap.
    assert a.post("/v1/cards", json={"word": "one"}).status_code == 200
    # Another install (different network) is unaffected.
    assert _client(B, ip="198.51.100.9").post("/v1/cards", json={"word": "three"}).status_code == 200


def test_per_ip_daily_image_cap(counting_xai, monkeypatch):
    monkeypatch.setenv("HOPESVOICE_IP_IMAGE_DAILY_CAP", "1")
    assert _client(A).post("/v1/cards", json={"word": "one"}).status_code == 200
    resp = _client(B).post("/v1/cards", json={"word": "two"})
    assert resp.status_code == 429 and "network" in resp.json()["detail"]


def test_global_tts_cap_checked_before_any_spend(counting_xai, monkeypatch):
    monkeypatch.setenv("HOPESVOICE_TTS_DAILY_CAP", "1")
    assert _client(A).post("/v1/cards", json={"word": "one"}).status_code == 200
    resp = _client(A).post("/v1/cards", json={"word": "two"})
    assert resp.status_code == 429
    assert len(counting_xai["image"]) == 1, "no picture is paid for when the voice would be refused"


def test_per_minute_write_burst(counting_xai, monkeypatch):
    monkeypatch.setenv("HOPESVOICE_INSTALL_WRITES_PER_MINUTE", "3")
    a = _client(A)
    codes = [a.post("/v1/folders", json={"name": f"F{i}"}).status_code for i in range(4)]
    assert codes == [200, 200, 200, 429]


def test_admin_token_skips_per_install_caps(counting_xai, monkeypatch):
    monkeypatch.setenv("HOPESVOICE_ADMIN_TOKEN", "secret-admin")
    monkeypatch.setenv("HOPESVOICE_INSTALL_IMAGE_DAILY_CAP", "0")
    assert _client(A).post("/v1/cards", json={"word": "one"}).status_code == 429
    assert _client(A, token="secret-admin").post("/v1/cards", json={"word": "one"}).status_code == 200


# ---------------------------------------------------------------------------
# Usage endpoint
# ---------------------------------------------------------------------------


def test_admin_usage_counts_hits_and_misses(counting_xai, monkeypatch):
    monkeypatch.setenv("HOPESVOICE_ADMIN_TOKEN", "secret-admin")
    assert _client(A).post("/v1/cards", json={"word": "kite"}).status_code == 200
    assert _client(B, ip="198.51.100.3").post("/v1/cards", json={"word": "kite"}).status_code == 200

    assert _client(None).get("/v1/admin/usage").status_code == 401
    resp = _client(None, token="secret-admin").get("/v1/admin/usage", params={"days": 2})
    assert resp.status_code == 200, resp.text
    today = resp.json()["days"][0]
    assert today["global"]["image_miss"] == 1 and today["global"]["image_hit"] == 1
    assert today["global"]["tts_miss"] == 1 and today["global"]["tts_hit"] == 1
    rows = {r["install_id"]: r for r in today["top_installs"]}
    assert rows[A]["image_miss"] == 1 and rows[B]["image_hit"] == 1 and rows[B]["image_miss"] == 0
    assert today["installs_active"] == 2
    raw = (app_main.SYSTEM_DIR / "usage" / f"{today['date']}.json").read_text()
    assert "203.0.113.7" not in raw and "198.51.100.3" not in raw, "IPs are stored hashed"


# ---------------------------------------------------------------------------
# Public pages and docs
# ---------------------------------------------------------------------------


def test_privacy_and_support_pages(anon_client):
    for path in ("/privacy", "/support"):
        resp = anon_client.get(path)
        assert resp.status_code == 200
        assert resp.headers["content-type"].startswith("text/html")
        assert "email.djhope@gmail.com" in resp.text
        assert "github" not in resp.text.lower()
        assert "<script" not in resp.text.lower()


def test_api_docs_hidden(anon_client):
    for path in ("/docs", "/redoc", "/openapi.json"):
        assert anon_client.get(path).status_code == 404
