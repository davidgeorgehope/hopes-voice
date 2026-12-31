#!/usr/bin/env python3
"""Event-driven squash-merge helper for davidgeorgehope/hopes-voice PRs.

Checks open non-draft PRs targeting main from same-repo branches authored by
davidgeorgehope, and squash-merges + deletes the branch once:
  - no hold label (do-not-merge, hold, wip) is present
  - all expected CI checks for the PR's changed files exist on head_sha
  - every check run on head_sha (excluding auto-merge itself) has succeeded
  - commit statuses (if any) have succeeded
  - there are zero unresolved review threads (including Cursor Bugbot)
"""

from __future__ import annotations

import fnmatch
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

ALLOWED_AUTHOR = "davidgeorgehope"
HOLD_LABELS = frozenset({"do-not-merge", "hold", "wip"})
IGNORED_CHECK_NAMES = frozenset({"auto-merge", "Auto-merge eligible PRs", "retry"})
PASSING_CONCLUSIONS = frozenset({"success", "neutral", "skipped"})
ALWAYS_REQUIRED_CHECKS = ("swiftlint", "ktlint + detekt", "ruff + mypy")

# Mirrors the path filters in .github/workflows/*.yml so we never merge before
# path-filtered checks have even been created on the head commit.
PATH_REQUIRED_CHECKS: tuple[tuple[tuple[str, ...], tuple[str, ...]], ...] = (
    (
        (
            "ios/**",
            ".github/workflows/ios.yml",
            ".github/workflows/retry-unacquired-macos.yml",
            ".github/scripts/retry_unacquired.py",
            "docs/models/traces/**",
        ),
        ("xcodebuild test",),
    ),
    (
        (
            "android/**",
            ".github/workflows/android.yml",
            "docs/models/traces/**",
            "docs/ANDROID.md",
            "docs/ANDROID_PARITY.md",
        ),
        ("test",),
    ),
    (
        ("backend/**", "docs/CONTRACT.md", ".github/workflows/backend.yml"),
        ("pytest",),
    ),
    (
        (
            "docs/models/**",
            "scripts/check-models.sh",
            "scripts/model-traces.py",
            ".github/workflows/models.yml",
        ),
        ("TLC models",),
    ),
    (
        (
            "tests/shared/**",
            "android/**",
            "ios/**",
            "docs/PARITY.md",
            ".github/workflows/shared-spec.yml",
            ".github/workflows/retry-unacquired-macos.yml",
            ".github/scripts/retry_unacquired.py",
        ),
        ("spec, fixtures, parity data", "shared spec on an Android emulator"),
    ),
)


def _path_matches(path: str, pattern: str) -> bool:
    if pattern.endswith("/**"):
        prefix = pattern[:-3]
        return path == prefix or path.startswith(prefix + "/")
    return fnmatch.fnmatch(path, pattern)


def expected_checks_for_files(changed_files: list[str]) -> set[str]:
    needed: set[str] = set(ALWAYS_REQUIRED_CHECKS)
    for patterns, checks in PATH_REQUIRED_CHECKS:
        if any(_path_matches(f, pat) for f in changed_files for pat in patterns):
            needed.update(checks)
    return needed


def evaluate_pr_eligibility(
    pr: dict[str, Any],
    repo_full_name: str,
    changed_files: list[str],
    check_runs: list[dict[str, Any]],
    commit_status: dict[str, Any],
    unresolved_threads: int,
) -> tuple[bool, str]:
    if pr.get("state") != "open":
        return False, "PR is not open"
    if pr.get("draft"):
        return False, "PR is a draft"
    base = pr.get("base") or {}
    head = pr.get("head") or {}
    if base.get("ref") != "main":
        return False, f"base branch is {base.get('ref')!r}, not 'main'"

    base_repo = base.get("repo") or {}
    head_repo = head.get("repo") or {}
    if (
        not head_repo
        or head_repo.get("fork")
        or head_repo.get("full_name") != repo_full_name
        or head_repo.get("id") != base_repo.get("id")
    ):
        return False, "fork or external repository PR (never auto-merge)"

    author = (pr.get("user") or {}).get("login")
    if author != ALLOWED_AUTHOR:
        return False, f"author {author!r} != {ALLOWED_AUTHOR!r}"

    labels = {str(lb.get("name", "")).lower() for lb in pr.get("labels") or []}
    hold = sorted(labels & HOLD_LABELS)
    if hold:
        return False, f"hold label present: {', '.join(hold)}"

    if pr.get("mergeable_state") == "dirty":
        return False, "PR has merge conflicts"

    if unresolved_threads > 0:
        return False, f"{unresolved_threads} unresolved review thread(s)"

    # Keep latest check run per check name
    latest: dict[str, dict[str, Any]] = {}
    for cr in check_runs:
        name = str(cr.get("name") or "")
        if not name or name in IGNORED_CHECK_NAMES:
            continue
        prev = latest.get(name)
        if prev is None or int(cr.get("id") or 0) > int(prev.get("id") or 0):
            latest[name] = cr

    if not latest:
        return False, "no CI check runs created yet on head commit"

    needed = expected_checks_for_files(changed_files)
    missing = sorted(needed - set(latest.keys()))
    if missing:
        return False, f"expected check(s) not yet created: {', '.join(missing)}"

    pending = sorted(name for name, cr in latest.items() if cr.get("status") != "completed")
    if pending:
        return False, f"check(s) still running: {', '.join(pending)}"

    failed = sorted(
        f"{name}={cr.get('conclusion')}"
        for name, cr in latest.items()
        if cr.get("conclusion") not in PASSING_CONCLUSIONS
    )
    if failed:
        return False, f"check(s) did not succeed: {', '.join(failed)}"

    statuses = commit_status.get("statuses") or []
    if statuses and commit_status.get("state") != "success":
        return False, f"commit status state is {commit_status.get('state')!r}"

    return True, f"eligible ({len(latest)} checks green, 0 unresolved threads)"


class GitHubClient:
    def __init__(self, token: str, api_base: str = "https://api.github.com") -> None:
        self.token = token
        self.api_base = api_base.rstrip("/")

    def request(self, method: str, path: str, body: dict[str, Any] | None = None) -> Any:
        url = path if path.startswith("http") else f"{self.api_base}{path}"
        data = json.dumps(body).encode("utf-8") if body is not None else None
        req = urllib.request.Request(
            url,
            data=data,
            method=method,
            headers={
                "Authorization": f"Bearer {self.token}",
                "Accept": "application/vnd.github+json",
                "X-GitHub-Api-Version": "2022-11-28",
                "User-Agent": "hopes-voice-auto-merge",
                **({"Content-Type": "application/json"} if data is not None else {}),
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                raw = resp.read().decode("utf-8")
                return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as e:
            detail = e.read().decode("utf-8", errors="replace")
            raise RuntimeError(f"GitHub API {method} {path} failed ({e.code}): {detail[:400]}") from e

    def list_open_prs(self, repo: str) -> list[dict[str, Any]]:
        result = self.request("GET", f"/repos/{repo}/pulls?state=open&base=main&per_page=50")
        return list(result) if isinstance(result, list) else []

    def get_pr_files(self, repo: str, number: int) -> list[str]:
        files: list[str] = []
        page = 1
        while True:
            batch = self.request(
                "GET", f"/repos/{repo}/pulls/{number}/files?per_page=100&page={page}"
            )
            if not isinstance(batch, list) or not batch:
                break
            files.extend(str(item["filename"]) for item in batch if "filename" in item)
            if len(batch) < 100:
                break
            page += 1
        return files

    def get_check_runs(self, repo: str, sha: str) -> list[dict[str, Any]]:
        runs: list[dict[str, Any]] = []
        page = 1
        while True:
            data = self.request(
                "GET", f"/repos/{repo}/commits/{sha}/check-runs?per_page=100&page={page}"
            )
            batch = data.get("check_runs") or []
            runs.extend(batch)
            if len(batch) < 100:
                break
            page += 1
        return runs

    def get_commit_status(self, repo: str, sha: str) -> dict[str, Any]:
        data = self.request("GET", f"/repos/{repo}/commits/{sha}/status")
        return data if isinstance(data, dict) else {}

    def count_unresolved_threads(self, repo: str, number: int) -> int:
        owner, name = repo.split("/", 1)
        query = """
        query($owner: String!, $name: String!, $number: Int!, $after: String) {
          repository(owner: $owner, name: $name) {
            pullRequest(number: $number) {
              reviewThreads(first: 100, after: $after) {
                nodes { isResolved }
                pageInfo { hasNextPage endCursor }
              }
            }
          }
        }
        """
        unresolved = 0
        after: str | None = None
        while True:
            resp = self.request(
                "POST",
                "/graphql",
                {
                    "query": query,
                    "variables": {"owner": owner, "name": name, "number": number, "after": after},
                },
            )
            if resp.get("errors"):
                raise RuntimeError(f"GraphQL error: {resp['errors']}")
            threads = (
                ((resp.get("data") or {}).get("repository") or {})
                .get("pullRequest", {})
                .get("reviewThreads", {})
            )
            for node in threads.get("nodes") or []:
                if not node.get("isResolved"):
                    unresolved += 1
            page_info = threads.get("pageInfo") or {}
            if not page_info.get("hasNextPage"):
                break
            after = page_info.get("endCursor")
        return unresolved

    def squash_merge_and_delete_branch(self, repo: str, number: int, head_sha: str, head_ref: str) -> None:
        self.request(
            "PUT",
            f"/repos/{repo}/pulls/{number}/merge",
            {"merge_method": "squash", "sha": head_sha},
        )
        if head_ref and head_ref != "main":
            encoded_ref = urllib.parse.quote(head_ref, safe="/")
            try:
                self.request("DELETE", f"/repos/{repo}/git/refs/heads/{encoded_ref}")
            except RuntimeError as e:
                print(f"PR #{number}: merged, but branch delete {head_ref!r} note: {e}", file=sys.stderr)


def main() -> int:
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN") or ""
    repo = os.environ.get("GITHUB_REPOSITORY") or ""
    dry_run = os.environ.get("AUTO_MERGE_DRY_RUN") == "1"
    if not token or not repo:
        print("GH_TOKEN and GITHUB_REPOSITORY are required", file=sys.stderr)
        return 2

    client = GitHubClient(token)
    prs = client.list_open_prs(repo)
    if not prs:
        print("No open PRs targeting main.")
        return 0

    merged_any = False
    for pr in prs:
        num = int(pr["number"])
        head = pr.get("head") or {}
        head_sha = str(head.get("sha") or "")
        head_ref = str(head.get("ref") or "")
        files = client.get_pr_files(repo, num)
        checks = client.get_check_runs(repo, head_sha)
        status = client.get_commit_status(repo, head_sha)
        unresolved = client.count_unresolved_threads(repo, num)
        ok, reason = evaluate_pr_eligibility(pr, repo, files, checks, status, unresolved)
        print(f"PR #{num} ({head_ref} @ {head_sha[:7]}): {'MERGE' if ok else 'SKIP'} - {reason}")
        if ok and not dry_run:
            client.squash_merge_and_delete_branch(repo, num, head_sha, head_ref)
            print(f"PR #{num}: squash-merged and deleted branch {head_ref}")
            merged_any = True

    if not merged_any:
        print("No PRs merged in this pass.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
