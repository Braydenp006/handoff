"""The shared job table.

One dict, `RUNS`, is shared by every thread of a run: it is what the reporter
reads and what the state journal is written from.
"""

RUNS = {}


def reset():
    """Empty the table; used by the tests and by the probe."""
    RUNS.clear()


def publish(job, run):
    """Store a fresh dict for one job, replacing whatever was there."""
    RUNS[job] = dict(run)
    return RUNS[job]


def entry(job):
    """A copy of one job's entry, so a caller cannot poke the shared table."""
    return dict(RUNS.get(job, {}))


def merged(job, **fields):
    """A new dict: the job's current entry with `fields` on top of it."""
    run = dict(RUNS.get(job, {}))
    run.update(fields)
    return run


def apply_defaults(job, defaults):
    """Fill in defaults on a copy of a job's entry and return the copy."""
    run = dict(RUNS.get(job, {}))
    for key, value in defaults.items():
        run.setdefault(key, value)
    return run


def reserve_budget(job, seconds):
    """Charge time against the job's entry, in place, and return that entry."""
    run = RUNS.setdefault(job, {"job": job})
    run["budget"] = run.get("budget", 0) + seconds
    return run
