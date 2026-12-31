#!/usr/bin/env python3
"""Rerun macOS CI jobs that GitHub cancelled before any hosted runner acquired them (#198).

Only the individual unacquired job is rerun. Real test failures, build failures and manual
cancellations stay failed, so this never turns a run green without the tests passing.
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from collections.abc import Callable
from datetime import datetime
from typing import Any
from urllib.parse import quote

WORKFLOWS = ("ios.yml", "shared-spec.yml")
ALLOWED_PATHS = {f".github/workflows/{name}" for name in WORKFLOWS}
NO_RUNNER = "The job was not acquired by Runner of type hosted"
MAX_ATTEMPTS = 4  # the original run plus three retries
WATCH_SECONDS = 30 * 60
WATCH_INTERVAL = 30

Data = dict[str, Any]


class APIError(Exception):
    def __init__(self, path: str, message: str) -> None:
        super().__init__(f"{path}: {message}")
        self.message = message


class GitHub:
    def __init__(self, repo: str) -> None:
        self.repo = repo

    def call(self, path: str, method: str = "GET") -> Any:
        url = f"repos/{self.repo}/{path}"
        p = subprocess.run(
            ["gh", "api", "--method", method, url],
            capture_output=True,
            text=True,
            check=False,
        )
        if p.returncode:
            raise APIError(url, (p.stderr or p.stdout).strip())
        return json.loads(p.stdout) if p.stdout.strip() else None

    def get(self, path: str) -> Any:
        return self.call(path)

    def post(self, path: str) -> Any:
        return self.call(path, method="POST")


def pages(api: Any, path: str, key: str | None = None) -> list[Data]:
    result: list[Data] = []
    sep = "&" if "?" in path else "?"
    for page in range(1, 100):
        data = api.get(f"{path}{sep}per_page=100&page={page}")
        items = data[key] if key else data
        result.extend(items)
        if len(items) < 100:
            return result
    raise RuntimeError(f"too many pages: {path}")


def parse_time(value: str) -> datetime:
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def eligible_run(run: Data, repo: str) -> bool:
    head = (run.get("head_repository") or {}).get("full_name") or ""
    return (
        run.get("path", "").split("@")[0] in ALLOWED_PATHS
        and run.get("event") in ("push", "pull_request")
        and head.lower() == repo.lower()
        and run.get("status") == "completed"
        and run.get("conclusion") == "failure"
    )


def unacquired(api: Any, job: Data) -> bool:
    if job.get("conclusion") != "cancelled":
        return False
    if job.get("runner_id") or job.get("runner_name") or job.get("steps"):
        return False
    if not any(str(label).startswith(("macos-", "xcode-")) for label in job.get("labels") or []):
        return False
    annotations = pages(api, f"check-runs/{int(job['id'])}/annotations")
    return any(NO_RUNNER in (a.get("message") or "") for a in annotations)


def superseded(api: Any, run: Data) -> bool:
    """A newer run of the same workflow on the same branch already tests a later commit."""
    branch = run.get("head_branch")
    if not branch:
        return False
    workflow = int(run["workflow_id"])
    data = api.get(
        f"actions/workflows/{workflow}/runs?branch={quote(branch, safe='')}&per_page=30"
    )
    for other in data.get("workflow_runs", []):
        if int(other["id"]) == int(run["id"]):
            continue
        if parse_time(other["created_at"]) <= parse_time(run["created_at"]):
            continue
        if other.get("event") != run.get("event"):
            continue
        other_head = (other.get("head_repository") or {}).get("full_name")
        run_head = (run.get("head_repository") or {}).get("full_name")
        if other_head == run_head and other.get("conclusion") != "cancelled":
            return True
    return False


def candidates(api: Any, run: Data) -> list[Data]:
    attempt = int(run["run_attempt"])
    jobs = pages(api, f"actions/runs/{int(run['id'])}/attempts/{attempt}/jobs", "jobs")
    if any(j.get("status") != "completed" for j in jobs):
        return []
    # Rerunning an individual job leaves every other job's result intact. A real failure
    # elsewhere still keeps the whole run failed.
    return [j for j in jobs if unacquired(api, j)]


def process(
    api: Any,
    repo: str,
    run_id: int,
    dry_run: bool = False,
    delay: int = 0,
    started: list[tuple[int, str]] | None = None,
) -> bool:
    run = api.get(f"actions/runs/{run_id}")
    if not eligible_run(run, repo):
        print(f"run {run_id}: not eligible")
        return False
    attempt = int(run["run_attempt"])
    if attempt >= MAX_ATTEMPTS:
        print(f"run {run_id}: reached {MAX_ATTEMPTS} attempts; leaving it failed")
        return False
    jobs = candidates(api, run)
    if not jobs:
        print(f"run {run_id}: no isolated macOS runner-acquisition failure")
        return False
    if len(jobs) != 1:
        # Each monitored workflow currently has only one macOS job.
        raise RuntimeError(f"run {run_id}: expected one unacquired macOS job, found {len(jobs)}")
    if superseded(api, run):
        print(f"run {run_id}: a newer run of the same workflow and branch exists; skipping")
        return False
    job = jobs[0]
    if dry_run:
        print(f"run {run_id}: would rerun job {job['id']} ({job['name']}), attempt {attempt + 1}")
        return True
    if delay:
        time.sleep(delay * attempt)
    current = api.get(f"actions/runs/{run_id}")
    if not eligible_run(current, repo) or int(current["run_attempt"]) != attempt:
        print(f"run {run_id}: changed while waiting; skipping")
        return False
    if delay and superseded(api, current):
        print(f"run {run_id}: superseded while waiting; skipping")
        return False
    try:
        api.post(f"actions/jobs/{int(job['id'])}/rerun")
    except APIError:
        # A manual rerun can overlap this one. Accept that only if
        # another attempt really started.
        current = api.get(f"actions/runs/{run_id}")
        if int(current["run_attempt"]) > attempt or current.get("status") != "completed":
            print(f"run {run_id}: already rerun elsewhere")
            return False
        raise
    if started is not None:
        started.append((attempt + 1, str(job["name"])))
    print(f"run {run_id}: reran job {job['id']} ({job['name']}); attempt {attempt + 1} of {MAX_ATTEMPTS}")
    return True


def wait_for_retry(
    api: Any,
    run_id: int,
    attempt: int,
    job_name: str,
    sleep: Callable[[float], None] = time.sleep,
    clock: Callable[[], float] = time.monotonic,
) -> bool:
    """Wait only until the rerun gets a runner or finishes. True means it finished."""
    deadline = clock() + WATCH_SECONDS
    while True:
        run = api.get(f"actions/runs/{run_id}")
        current = int(run["run_attempt"])
        if current > attempt:
            print(f"run {run_id}: another attempt started; stopping")
            return False
        if current == attempt:
            if run.get("status") == "completed":
                return True
            jobs = pages(api, f"actions/runs/{run_id}/attempts/{attempt}/jobs", "jobs")
            for job in jobs:
                if job.get("name") == job_name and (job.get("runner_id") or job.get("runner_name")):
                    print(f"run {run_id}: attempt {attempt} acquired a runner")
                    return False
        if clock() >= deadline:
            raise RuntimeError(f"run {run_id}: timed out watching attempt {attempt}")
        sleep(WATCH_INTERVAL)


def recover(api: Any, repo: str, run_id: int, dry_run: bool = False, delay: int = 0) -> None:
    """Follow our own reruns, because GITHUB_TOKEN reruns may not emit workflow_run."""
    while True:
        started: list[tuple[int, str]] = []
        if not process(api, repo, run_id, dry_run=dry_run, delay=delay, started=started) or dry_run:
            return
        attempt, name = started[0]
        if not wait_for_retry(api, run_id, attempt, name):
            return


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY"))
    parser.add_argument("--run", type=int, nargs="+", required=True)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--watch", action="store_true", help="watch reruns and retry if they also get no runner")
    parser.add_argument("--delay", type=int, default=0, help="seconds to wait, multiplied by the attempt number")
    args = parser.parse_args()
    if not args.repo:
        parser.error("--repo or GITHUB_REPOSITORY is required")
    api = GitHub(args.repo)
    errors = 0
    for run_id in args.run:
        try:
            if args.watch:
                recover(api, args.repo, run_id, dry_run=args.dry_run, delay=args.delay)
            else:
                process(api, args.repo, run_id, dry_run=args.dry_run, delay=args.delay)
        except (APIError, RuntimeError) as exc:
            print(f"::error::run {run_id}: {exc}", file=sys.stderr)
            errors += 1
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
