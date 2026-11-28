"""POST /v1/cards with image_from reuses an existing picture instead of generating one."""

from __future__ import annotations

from pathlib import Path

from app import main as app_main


def test_new_card_copies_an_existing_picture_and_makes_only_the_voice(client, mock_xai, monkeypatch):
    assert client.post("/v1/cards", json={"word": "cookie"}).status_code == 200
    cookie = client.get("/assets/cookie/image.png").content

    calls: list[str] = []

    async def no_image(client, word: str, dest: Path, hint=None):
        calls.append(word)
        raise AssertionError("must not generate a picture")

    monkeypatch.setattr(app_main, "generate_image", no_image)
    res = client.post("/v1/cards", json={"word": "biscuit", "image_from": "cookie"})
    assert res.status_code == 200, res.text
    assert res.json()["slug"] == "biscuit"
    assert client.get("/assets/biscuit/image.png").content == cookie
    assert client.get("/assets/biscuit/audio.mp3").status_code == 200
    assert calls == []
    assert app_main.read_meta("biscuit")["image_model"] == "copy:cookie"


def test_image_from_an_unknown_card_is_404(client, mock_xai):
    res = client.post("/v1/cards", json={"word": "biscuit", "image_from": "nope"})
    assert res.status_code == 404
    assert client.get("/assets/biscuit/image.png").status_code == 404
