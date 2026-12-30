import copy
import unittest
from typing import Any
from unittest.mock import patch

import retry_unacquired as retry

REPO = "davidgeorgehope/hopes-voice"


class FakeAPI:
    def __init__(self) -> None:
        self.run: dict[str, Any] = {
            "id": 10,
            "workflow_id": 5,
            "path": ".github/workflows/shared-spec.yml",
            "event": "push",
            "head_repository": {"full_name": REPO},
            "head_branch": "main",
            "status": "completed",
            "conclusion": "failure",
            "run_attempt": 1,
            "created_at": "2026-12-25T07:45:35Z",
            "updated_at": "2026-12-25T08:00:37Z",
        }
        self.jobs: list[dict[str, Any]] = [
            {"id": 20, "name": "shared spec on an Android emulator", "status": "completed",
             "conclusion": "success", "runner_id": 3, "runner_name": "runner", "steps": [{}],
             "labels": ["ubuntu-latest"]},
            {"id": 21, "name": "shared spec on an iOS simulator", "status": "completed",
             "conclusion": "cancelled", "runner_id": 0, "runner_name": "", "steps": [],
             "labels": ["macos-latest"]},
        ]
        self.annotations = [
            {"message": "The job was not acquired by Runner of type hosted even after multiple attempts"},
            {"message": "Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times."},
        ]
        self.runs: list[dict[str, Any]] = []
        self.posts: list[str] = []
        self.post_error = False

    def get(self, path: str) -> Any:
        if path == "actions/runs/10":
            return copy.deepcopy(self.run)
        if path.startswith("actions/runs/10/attempts/"):
            return {"jobs": copy.deepcopy(self.jobs)}
        if path.startswith("check-runs/21/annotations"):
            return copy.deepcopy(self.annotations)
        if path.startswith("actions/workflows/"):
            return {"workflow_runs": copy.deepcopy(self.runs)}
        raise AssertionError(path)

    def post(self, path: str) -> Any:
        if self.post_error:
            raise retry.APIError(path, "HTTP 403")
        self.posts.append(path)
        return None


class RetryTests(unittest.TestCase):
    def setUp(self) -> None:
        self.api = FakeAPI()

    def assert_no_retry(self) -> None:
        self.assertFalse(retry.process(self.api, REPO, 10))
        self.assertEqual(self.api.posts, [])

    def test_reruns_only_the_job_that_never_got_a_runner(self) -> None:
        self.assertTrue(retry.process(self.api, REPO, 10))
        self.assertEqual(self.api.posts, ["actions/jobs/21/rerun"])

    def test_dry_run_does_not_rerun(self) -> None:
        self.assertTrue(retry.process(self.api, REPO, 10, dry_run=True))
        self.assertEqual(self.api.posts, [])

    def test_test_failure_is_not_rerun(self) -> None:
        self.api.jobs[1].update(conclusion="failure", runner_id=4, runner_name="runner", steps=[{}])
        self.assert_no_retry()

    def test_other_failed_job_is_not_rerun(self) -> None:
        self.api.jobs[0]["conclusion"] = "failure"
        self.assertTrue(retry.process(self.api, REPO, 10))
        self.assertEqual(self.api.posts, ["actions/jobs/21/rerun"])

    def test_manual_cancellation_is_not_rerun(self) -> None:
        self.api.annotations = []
        self.assert_no_retry()
        self.api.run["conclusion"] = "cancelled"
        self.assert_no_retry()

    def test_job_that_started_is_not_rerun(self) -> None:
        self.api.jobs[1].update(runner_id=4, runner_name="runner", steps=[{}])
        self.assert_no_retry()

    def test_android_job_is_not_rerun(self) -> None:
        self.api.jobs[1]["labels"] = ["ubuntu-latest"]
        self.assert_no_retry()

    def test_attempt_limit(self) -> None:
        self.api.run["run_attempt"] = retry.MAX_ATTEMPTS
        self.assert_no_retry()
        self.api.run["run_attempt"] = retry.MAX_ATTEMPTS - 1
        self.assertTrue(retry.process(self.api, REPO, 10))

    def test_fork_and_other_workflows_are_not_rerun(self) -> None:
        self.api.run["head_repository"] = {"full_name": "someone/fork"}
        self.assert_no_retry()
        self.api.run["head_repository"] = {"full_name": REPO}
        self.api.run["path"] = ".github/workflows/android.yml"
        self.assert_no_retry()

    def test_active_or_successful_run_is_not_rerun(self) -> None:
        self.api.run.update(status="in_progress", conclusion=None)
        self.assert_no_retry()
        self.api.run.update(status="completed", conclusion="success")
        self.assert_no_retry()

    def test_superseded_run_is_not_rerun(self) -> None:
        newer = copy.deepcopy(self.api.run)
        newer.update(id=11, created_at="2026-12-25T09:00:00Z", conclusion="success")
        self.api.runs = [self.api.run, newer]
        self.assert_no_retry()

    def test_permission_error_is_reported(self) -> None:
        self.api.post_error = True
        with self.assertRaises(retry.APIError):
            retry.process(self.api, REPO, 10)

    def test_watch_stops_when_rerun_acquires_a_runner(self) -> None:
        self.api.run.update(run_attempt=2, status="in_progress", conclusion=None)
        self.api.jobs[1].update(status="in_progress", conclusion=None, runner_id=8, runner_name="runner")
        self.assertFalse(retry.wait_for_retry(self.api, 10, 2, "shared spec on an iOS simulator", sleep=lambda _: self.fail("should not wait")))

    def test_watch_waits_for_new_attempt_to_appear(self) -> None:
        sleeps: list[float] = []

        def advance(seconds: float) -> None:
            sleeps.append(seconds)
            self.api.run["run_attempt"] = 2

        self.assertTrue(
            retry.wait_for_retry(self.api, 10, 2, "shared spec on an iOS simulator", sleep=advance)
        )
        self.assertEqual(sleeps, [retry.WATCH_INTERVAL])

    def test_recovery_retries_repeated_capacity_failures_until_limit(self) -> None:
        def finish(*args: Any) -> bool:
            self.api.run["run_attempt"] += 1
            return True

        with patch.object(retry, "wait_for_retry", side_effect=finish):
            retry.recover(self.api, REPO, 10)
        self.assertEqual(len(self.api.posts), retry.MAX_ATTEMPTS - 1)

    def test_recovery_does_not_retry_a_test_failure_after_rerun(self) -> None:
        def finish(*args: Any) -> bool:
            self.api.run["run_attempt"] += 1
            self.api.jobs[1].update(conclusion="failure", runner_id=8, runner_name="runner", steps=[{}])
            return True

        with patch.object(retry, "wait_for_retry", side_effect=finish):
            retry.recover(self.api, REPO, 10)
        self.assertEqual(len(self.api.posts), 1)

    def test_watch_timeout_is_reported(self) -> None:
        self.api.run.update(run_attempt=2, status="queued", conclusion=None)
        self.api.jobs[1].update(status="queued", conclusion=None)
        ticks = iter([0.0, float(retry.WATCH_SECONDS)])
        with self.assertRaises(RuntimeError):
            retry.wait_for_retry(
                self.api, 10, 2, "shared spec on an iOS simulator",
                sleep=lambda _: None, clock=lambda: next(ticks),
            )


if __name__ == "__main__":
    unittest.main()
