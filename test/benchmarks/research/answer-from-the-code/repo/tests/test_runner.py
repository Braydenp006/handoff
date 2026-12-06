"""Smoke tests for the runner: rows, one retry, no retry for a timeout."""

import os
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if ROOT not in sys.path:
    sys.path.insert(0, ROOT)

from planner import audit, runner, state  # noqa: E402


def failing(job):
    raise runner.JobError("boom")


def slow(job):
    raise runner.TimeoutExpired("slow")


class RunnerTest(unittest.TestCase):
    def setUp(self):
        state.reset()
        audit.reset()

    def test_a_job_leaves_rows_and_finishes(self):
        runner.run_job("a", {"FOO": "standard"})
        self.assertTrue(audit.rows())
        self.assertEqual(state.entry("a")["status"], "ok")

    def test_a_failure_is_tried_twice(self):
        with self.assertRaises(runner.JobError):
            runner.run_job("a", {"FOO": "standard"}, task=failing)
        self.assertEqual(state.entry("a")["attempts"], 2)

    def test_a_timeout_is_not_retried(self):
        with self.assertRaises(runner.TimeoutExpired):
            runner.run_job("a", {"FOO": "standard"}, task=slow)
        self.assertEqual(state.entry("a")["attempts"], 1)

    def test_a_large_worker_request_is_clamped(self):
        self.assertEqual(runner.plan_workers(8), runner.plan_workers(500))

    def test_a_plan_reports_the_threads_it_used(self):
        self.assertEqual(runner.run_plan(list("abc"), {"FOO": "fast"}, 8), 4)


if __name__ == "__main__":
    unittest.main()
