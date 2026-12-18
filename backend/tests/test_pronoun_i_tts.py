"""Tests for lone pronoun I substitution in server TTS (#136)."""

from __future__ import annotations

import asyncio
import json
from pathlib import Path

import httpx

import app.main as main

SHARED_CASE = Path(__file__).resolve().parents[2] / "tests" / "shared" / "cases" / "pronoun-i.json"


def test_shared_pronoun_i_utterances() -> None:
    shared = json.loads(SHARED_CASE.read_text(encoding="utf-8"))
    for item in shared["utterances"]:
        expected = item["expected"]
        assert main.tts_spoken_text(item["input"]) == expected, item["why"]


def test_tts_cache_path_shares_eye_and_not_sentence() -> None:
    assert main.tts_cache_path("I") == main.tts_cache_path("eye")
    assert main.tts_cache_path("  I  ") == main.tts_cache_path("eye")
    assert main.tts_cache_path("I want pizza") != main.tts_cache_path("eye want pizza")


def test_generate_tts_sends_eye_for_lone_i(tmp_path: Path, monkeypatch) -> None:
    seen: list[dict] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(json.loads(request.content.decode("utf-8")))
        return httpx.Response(200, content=b"ID3fake-mp3", headers={"content-type": "audio/mpeg"})

    monkeypatch.setattr(main, "load_xai_api_key", lambda: "test-key")
    monkeypatch.setattr(main, "XAI_BASE", "http://test-tts.local/v1")
    transport = httpx.MockTransport(handler)

    async def run() -> None:
        async with httpx.AsyncClient(transport=transport) as client:
            await main.generate_tts(client, "I", tmp_path / "i.mp3")
            await main.generate_tts(client, "I want pizza", tmp_path / "sentence.mp3")

    asyncio.run(run())
    assert [p["text"] for p in seen] == ["eye", "I want pizza"]
