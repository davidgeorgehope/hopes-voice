"""Reuse generated pictures: same (word, hint), close variants, reroll history, spend."""

from __future__ import annotations

from pathlib import Path

from app import main as app_main
from app import picture_library as lib


def _recording_image(calls: list):
    async def fake_image(client, word: str, dest: Path, hint=None):
        calls.append((word, hint))
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(b"\x89PNG\r\n\x1a\n" + f"{word}:{hint}:{len(calls)+1}".encode())
        return {
            "bytes": dest.stat().st_size,
            "prompt": app_main.pecs_prompt(word, hint),
            "model": "mock-image",
        }

    return fake_image


def test_stem_candidates_cover_plurals_and_tenses():
    assert "dog" in lib.stem_candidates("dogs")
    assert "dog" in lib.stem_candidates("Dogs")
    assert lib.forms_overlap("dog", "  DOG  ")
    assert lib.forms_overlap("cookie", "cookies")
    assert lib.forms_overlap("run", "running")
    assert lib.forms_overlap("eat", "ate")
    # Short or distinct words must not collapse into each other.
    assert not lib.forms_overlap("I", "is")
    assert not lib.forms_overlap("can", "cane")
    assert lib.library_key("Can", "  Able To  ") != lib.library_key("can", "soda can")


def test_second_request_same_word_and_hint_makes_zero_image_calls(client, mock_xai, monkeypatch):
    calls: list = []
    monkeypatch.setattr(app_main, "generate_image", _recording_image(calls))

    first = client.post("/v1/cards", json={"word": "cookie"})
    assert first.status_code == 200, first.text
    assert len(calls) == 1
    original = client.get("/assets/cookie/image.png").content

    second = client.post("/v1/cards", json={"word": "cookie"})
    assert second.status_code == 200
    assert len(calls) == 1
    assert client.get("/assets/cookie/image.png").content == original

    # Deleting the board card must not forget the library picture.
    assert client.delete("/v1/cards/cookie").status_code == 200
    third = client.post("/v1/cards", json={"word": "Cookie"})
    assert third.status_code == 200, third.text
    assert len(calls) == 1
    assert client.get("/assets/cookie/image.png").content == original
    assert third.json()["slug"] == "cookie"


def test_close_variant_reuses_picture_and_only_makes_voice(client, mock_xai, monkeypatch):
    calls: list = []
    monkeypatch.setattr(app_main, "generate_image", _recording_image(calls))
    assert client.post("/v1/cards", json={"word": "dog"}).status_code == 200
    dog = client.get("/assets/dog/image.png").content
    dog_audio = client.get("/assets/dog/audio.mp3").content
    assert len(calls) == 1

    res = client.post("/v1/cards", json={"word": "dogs"})
    assert res.status_code == 200, res.text
    assert len(calls) == 1
    assert res.json()["slug"] == "dogs"
    assert client.get("/assets/dogs/image.png").content == dog
    assert client.get("/assets/dogs/audio.mp3").content != dog_audio
    assert app_main.read_meta("dogs")["image_model"].startswith("close:")


def test_whitespace_and_case_reuse_the_same_card(client, mock_xai, monkeypatch):
    calls: list = []
    monkeypatch.setattr(app_main, "generate_image", _recording_image(calls))
    assert client.post("/v1/cards", json={"word": "juice"}).status_code == 200
    assert client.post("/v1/cards", json={"word": "  Juice "}).status_code == 200
    assert len(calls) == 1


def test_meanings_are_separate_library_keys(client, mock_xai, monkeypatch):
    calls: list = []
    monkeypatch.setattr(app_main, "generate_image", _recording_image(calls))
    able = client.post("/v1/cards", json={"word": "can", "hint": "able to"})
    soda = client.post("/v1/cards", json={"word": "can", "hint": "soda can"})
    assert able.status_code == 200, able.text
    assert soda.status_code == 200, soda.text
    assert able.json()["slug"] == "can"
    assert soda.json()["slug"] == "can--soda-can"
    assert len(calls) == 2
    assert client.get("/assets/can/image.png").content != client.get("/assets/can--soda-can/image.png").content

    again = client.post("/v1/cards", json={"word": "can", "hint": "able to"})
    assert again.status_code == 200
    assert again.json()["slug"] == "can"
    assert len(calls) == 2


def test_missing_audio_does_not_regenerate_the_picture(client, mock_xai, monkeypatch):
    calls: list = []
    monkeypatch.setattr(app_main, "generate_image", _recording_image(calls))
    assert client.post("/v1/cards", json={"word": "juice"}).status_code == 200
    image = client.get("/assets/juice/image.png").content
    (app_main.DATA_DIR / "juice" / "audio.mp3").unlink()
    assert len(calls) == 1

    res = client.post("/v1/cards", json={"word": "juice"})
    assert res.status_code == 200, res.text
    assert len(calls) == 1
    assert client.get("/assets/juice/image.png").content == image
    assert client.get("/assets/juice/audio.mp3").status_code == 200


def test_reroll_keeps_history_and_restore_makes_zero_image_calls(client, mock_xai, monkeypatch):
    calls: list = []
    monkeypatch.setattr(app_main, "generate_image", _recording_image(calls))
    monkeypatch.setattr(app_main, "REGEN_COOLDOWN_SECONDS", 0)
    assert client.post("/v1/cards", json={"word": "juice"}).status_code == 200
    original = client.get("/assets/juice/image.png").content
    audio = client.get("/assets/juice/audio.mp3").content

    first = client.post("/v1/cards/juice/image")
    second = client.post("/v1/cards/juice/image")
    assert first.status_code == 200 and second.status_code == 200
    assert len(calls) == 3
    # The shared library picture is never replaced; this board points at its new picture.
    assert client.get("/assets/juice/image.png").content == original
    assert second.json()["image_url"] == "/assets/juice/history/002.png"
    assert client.get(second.json()["image_url"]).content != original
    assert client.get("/assets/juice/audio.mp3").content == audio
    board_item = next(i for i in client.get("/v1/board").json()["items"] if i["slug"] == "juice")
    assert board_item["image_url"] == "/assets/juice/history/002.png"

    listed = client.get("/v1/cards/juice/pictures")
    assert listed.status_code == 200, listed.text
    pictures = listed.json()["pictures"]
    assert len(pictures) == 3
    assert [p["current"] for p in pictures] == [False, True, False]
    library = next(p for p in pictures if p["url"] == "/assets/juice/image.png")

    restored = client.post("/v1/cards/juice/image", json={"restore": library["revision"]})
    assert restored.status_code == 200, restored.text
    assert len(calls) == 3, "restoring a picture must not call xAI"
    assert restored.json()["image_url"] == "/assets/juice/image.png"


def test_spend_counter_counts_images_and_voices(client, mock_xai, monkeypatch):
    monkeypatch.setattr(app_main, "REGEN_COOLDOWN_SECONDS", 0)
    assert client.post("/v1/cards", json={"word": "juice"}).status_code == 200
    assert client.post("/v1/cards", json={"word": "milk"}).status_code == 200
    assert client.post("/v1/cards/juice/image").status_code == 200

    spend = client.get("/v1/ops/spend")
    assert spend.status_code == 200, spend.text
    body = spend.json()
    assert body["images"] == 3
    assert body["voices"] == 2
    assert body["image_cap"] == app_main.REGEN_DAILY_CAP
    assert body["images_remaining"] == app_main.REGEN_DAILY_CAP - 3
    assert "date" in body


def test_new_pictures_share_the_daily_cap(client, mock_xai, monkeypatch):
    monkeypatch.setattr(app_main, "REGEN_DAILY_CAP", 1)
    assert client.post("/v1/cards", json={"word": "juice"}).status_code == 200
    res = client.post("/v1/cards", json={"word": "milk"})
    assert res.status_code == 429
