"""Command line entry point for the planner."""

import os
import sys

from . import runner


def parse(argv):
    """`--workers N`, `--timeout N`, and the plan lines that are left."""
    workers = runner.DEFAULT_WORKERS
    timeout = None
    plan = []
    rest = list(argv)
    while rest:
        arg = rest.pop(0)
        if arg == "--workers":
            workers = int(rest.pop(0))
        elif arg == "--timeout":
            timeout = int(rest.pop(0))
        else:
            plan.append(arg)
    return workers, timeout, plan


def exit_code(exc):
    """The code the shell sees for a run that raised."""
    if isinstance(exc, runner.JobError):
        return exc.status
    return 2


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    env = dict(os.environ)
    workers, timeout, plan = parse(argv)
    if not plan:
        print("nothing to run", file=sys.stderr)
        return 2
    try:
        started = runner.run_plan(plan, env, workers, cli_timeout=timeout)
    except runner.JobError as exc:
        return exit_code(exc)
    print("%d job(s) on %d thread(s)" % (len(plan), started))
    return 0


if __name__ == "__main__":
    sys.exit(main())
