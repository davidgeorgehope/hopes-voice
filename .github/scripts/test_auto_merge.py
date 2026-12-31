#!/usr/bin/env python3
"""Unit tests for .github/scripts/auto_merge.py."""

from __future__ import annotations

import unittest
from typing import Any

from auto_merge import evaluate_pr_eligibility, expected_checks_for_files

REPO = "davidgeorgehope/hopes-voice"


def make_pr(**overrides: Any) -> dict[str, Any]:
    pr: dict[str, Any] = {
        "number": 222,
        "state": "open",
        "draft": False,
        "mergeable_state": "clean",
        "user": {"login": "davidgeorgehope"},
        "labels": [],
        "base": {"ref": "main", "repo": {"id": 1, "full_name": REPO, "fork": False}},
        "head": {
            "ref": "fix/example",
            "sha": "abcdef1234567",
            "repo": {"id": 1, "full_name": REPO, "fork": False},
        },
    }
    pr.update(overrides)
    return pr


def green_checks(*names: str) -> list[dict[str, Any]]:
    return [
        {"id": i + 1, "name": n, "status": "completed", "conclusion": "success"}
        for i, n in enumerate(names)
    ]


class AutoMergeTests(unittest.TestCase):
    def test_eligible_lint_only_pr(self) -> None:
        ok, _ = evaluate_pr_eligibility(
            make_pr(),
            REPO,
            ["README.md"],
            green_checks("swiftlint", "ktlint + detekt", "ruff + mypy"),
            {"state": "pending", "statuses": []},
            0,
        )
        self.assertTrue(ok)

    def test_blocks_fork_pr(self) -> None:
        pr = make_pr()
        pr["head"]["repo"] = {"id": 2, "full_name": "someone/hopes-voice", "fork": True}
        ok, reason = evaluate_pr_eligibility(
            pr,
            REPO,
            ["README.md"],
            green_checks("swiftlint", "ktlint + detekt", "ruff + mypy"),
            {"statuses": []},
            0,
        )
        self.assertFalse(ok)
        self.assertIn("fork", reason)

    def test_blocks_wrong_author(self) -> None:
        ok, reason = evaluate_pr_eligibility(
            make_pr(user={"login": "otheruser"}),
            REPO,
            ["README.md"],
            green_checks("swiftlint", "ktlint + detekt", "ruff + mypy"),
            {"statuses": []},
            0,
        )
        self.assertFalse(ok)
        self.assertIn("author", reason)

    def test_blocks_draft_and_hold_label(self) -> None:
        ok, _ = evaluate_pr_eligibility(
            make_pr(draft=True),
            REPO,
            ["README.md"],
            green_checks("swiftlint", "ktlint + detekt", "ruff + mypy"),
            {"statuses": []},
            0,
        )
        self.assertFalse(ok)

        ok2, reason2 = evaluate_pr_eligibility(
            make_pr(labels=[{"name": "Do-Not-Merge"}]),
            REPO,
            ["README.md"],
            green_checks("swiftlint", "ktlint + detekt", "ruff + mypy"),
            {"statuses": []},
            0,
        )
        self.assertFalse(ok2)
        self.assertIn("hold label", reason2)

    def test_blocks_unresolved_review_threads(self) -> None:
        ok, reason = evaluate_pr_eligibility(
            make_pr(),
            REPO,
            ["README.md"],
            green_checks("swiftlint", "ktlint + detekt", "ruff + mypy"),
            {"statuses": []},
            1,
        )
        self.assertFalse(ok)
        self.assertIn("unresolved", reason)

    def test_blocks_before_expected_ios_checks_created(self) -> None:
        ok, reason = evaluate_pr_eligibility(
            make_pr(),
            REPO,
            ["ios/scripts/make-perf-board.swift"],
            green_checks("swiftlint", "ktlint + detekt", "ruff + mypy"),
            {"statuses": []},
            0,
        )
        self.assertFalse(ok)
        self.assertIn("xcodebuild test", reason)

    def test_ignores_self_and_uses_latest_check_run(self) -> None:
        checks = [
            {"id": 1, "name": "swiftlint", "status": "completed", "conclusion": "failure"},
            {"id": 2, "name": "swiftlint", "status": "completed", "conclusion": "success"},
            {"id": 3, "name": "ktlint + detekt", "status": "completed", "conclusion": "success"},
            {"id": 4, "name": "ruff + mypy", "status": "completed", "conclusion": "success"},
            {"id": 5, "name": "auto-merge", "status": "in_progress", "conclusion": None},
        ]
        ok, _ = evaluate_pr_eligibility(make_pr(), REPO, ["README.md"], checks, {"statuses": []}, 0)
        self.assertTrue(ok)

    def test_expected_checks_for_ios_file(self) -> None:
        checks = expected_checks_for_files(["ios/BestWishes/Foo.swift"])
        self.assertIn("xcodebuild test", checks)
        self.assertIn("shared spec on an Android emulator", checks)


if __name__ == "__main__":
    unittest.main()
