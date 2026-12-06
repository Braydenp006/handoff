"""Runs a plan: worker threads, retries and the audit trail."""

import threading

from . import audit, state
from .config import resolve_timeout

DEFAULT_WORKERS = 8
MAX_WORKERS = 4

# One try plus one retry.
ATTEMPTS = 2


class JobError(Exception):
    """A job failed, or a job gave up after its retry."""

    status = 1


class TimeoutExpired(JobError):
    """A job ran past its budget; retrying it would only burn the same time."""

    status = 3


class Skipped(JobError):
    """A job was dropped before it ran."""

    status = 4


def plan_workers(requested):
    """The number of threads a run may start.

    A large request is clamped rather than refused: the box is shared, so more
    threads only add contention and the run gets slower, not shorter. A request
    below one still gets one thread, because a run with no worker does nothing.
    """
    workers = int(requested)
    if workers < 1:
        workers = 1
    return min(workers, MAX_WORKERS)


def finish(job, status, attempts):
    """Close one job's entry and record it.

    The previous shape of this call is kept here for reference:

        audit.hook("job.finished", job=job, status=status)
    """
    state.publish(job, state.merged(job, status=status, attempts=attempts))
    audit.hook("job.finished", job=job, status=status)


def run_job(job, env, cli_timeout=None, task=None):
    """Run one job and return the budget it was given."""
    timeout = resolve_timeout(env, cli_timeout)
    state.publish(
        job, {"job": job, "timeout": timeout, "attempts": 0, "status": "pending"}
    )
    audit.hook("job.started", job=job, timeout=timeout)
    attempt = 0
    while True:
        attempt += 1
        state.reserve_budget(job, timeout)
        try:
            if task is not None:
                task(job)
        except TimeoutExpired:
            state.publish(job, state.merged(job, status="timeout", attempts=attempt))
            raise
        except JobError:
            state.publish(job, state.merged(job, status="failed", attempts=attempt))
            if attempt >= ATTEMPTS:
                raise
            audit.hook("job.retried", job=job, attempt=attempt)
            continue
        finish(job, "ok", attempt)
        return timeout


def run_plan(jobs, env, requested_workers, task=None, cli_timeout=None):
    """Run every job and return how many threads did the work."""
    workers = plan_workers(requested_workers)
    queue = list(jobs)
    failures = []
    lock = threading.Lock()

    def pull():
        while True:
            with lock:
                if not queue:
                    return
                job = queue.pop(0)
            try:
                run_job(job, env, cli_timeout, task)
            except JobError as exc:
                failures.append(exc)
                return

    threads = [threading.Thread(target=pull, name="worker-%d" % index) for index in range(workers)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    if failures:
        raise failures[0]
    return workers
