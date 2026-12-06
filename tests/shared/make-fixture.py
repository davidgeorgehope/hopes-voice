#!/usr/bin/env python3
"""Writes tests/shared/fixtures/folders.bestwishes.json: a small synthetic bestwishes.board/v1 board in the same shape
as the board the iOS behavior gate imports (ios/scripts/make-perf-board.swift): a Home board of folders "Topic N",
each folder holding words "word N-M". Text-only buttons, so no pictures or network are needed. Made-up words only.

  python3 tests/shared/make-fixture.py          rewrite the fixture
  python3 tests/shared/make-fixture.py --check  exit 1 if the committed fixture differs (CI)
"""
import json, os, sys

TOPICS, WORDS, COLS = 6, 16, 6
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "fixtures", "folders.bestwishes.json")


def board():
    home = [{"id": f"home:{i // COLS}:{i % COLS}", "row": i // COLS, "col": i % COLS, "type": "folder",
             "label": f"Topic {i + 1}", "target": f"topic-{i + 1}", "image": {"source": "none"}} for i in range(TOPICS)]
    boards = [{"id": "home", "title": "Home", "rows": 3, "cols": COLS, "cells": home}]
    for t in range(1, TOPICS + 1):
        cells = [{"id": f"topic-{t}:{j // COLS}:{j % COLS}", "row": j // COLS, "col": j % COLS, "type": "word",
                  "label": f"word {t}-{j + 1}", "image": {"source": "none"}} for j in range(WORDS)]
        boards.append({"id": f"topic-{t}", "title": f"Topic {t}", "rows": 3, "cols": COLS, "cells": cells})
    return {
        "format": "bestwishes.board/v1",
        "source": "synthetic-shared-spec-board",
        "profile": {"displayName": "Child 1", "homeBoard": "home", "grid": {"rows": 4, "cols": COLS}, "coreRow": [],
                    "colorScheme": "custom", "colors": {},
                    "messageBar": {"enabled": True, "speakOnTap": True, "speakOnBarTap": True, "clearAfterSpeak": False},
                    "folderBehavior": {"returnHomeAfterSelection": False}},
        "boards": boards,
    }


text = json.dumps(board(), indent=1, sort_keys=True) + "\n"
if "--check" in sys.argv:
    same = os.path.exists(OUT) and open(OUT).read() == text
    print("fixture up to date" if same else "fixture differs: run python3 tests/shared/make-fixture.py")
    sys.exit(0 if same else 1)
os.makedirs(os.path.dirname(OUT), exist_ok=True)
open(OUT, "w").write(text)
print(OUT)
