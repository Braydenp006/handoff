"""Print what the code actually does, one fact per line.

    python3 tools/probe.py

A scratch tool: it drives the package instead of describing it, so the notes can
be checked against real behaviour rather than against each other.
"""

import ast
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, ROOT)

from planner import audit, cli, config, runner, state  # noqa: E402


def hook_sites():
    """Calls of audit.hook that can execute, with docstrings left out."""
    sites = []
    package = os.path.join(ROOT, "planner")
    for name in sorted(os.listdir(package)):
        if not name.endswith(".py"):
            continue
        path = os.path.join(package, name)
        with open(path, encoding="utf-8") as handle:
            tree = ast.parse(handle.read(), path)
        for node in ast.walk(tree):
            if isinstance(node, ast.Call) and getattr(node.func, "attr", "") == "hook":
                sites.append("%s:%d" % (name, node.lineno))
    return sites


def raises(exc):
    def task(job):
        raise exc("probe")

    return task


def main():
    print("resolve_timeout(FOO=fixture)", config.resolve_timeout({"FOO": "fixture"}))
    print("resolve_timeout(FOO=deep)", config.resolve_timeout({"FOO": "deep"}))

    state.reset()
    audit.reset()
    runner.run_job("alpha", {"FOO": "standard"})
    before = state.RUNS["alpha"]
    state.reserve_budget("alpha", 1)
    print("reserve_budget kept the same dict", state.RUNS["alpha"] is before)
    print("rows after one job", len(audit.rows()))

    print("executable audit.hook call sites", hook_sites())

    try:
        runner.run_job("beta", {"FOO": "standard"}, task=raises(runner.TimeoutExpired))
    except runner.TimeoutExpired as exc:
        print("exit code for TimeoutExpired", cli.exit_code(exc))

    print("threads for --workers 8", runner.plan_workers(8))
    print("threads actually started for 6 jobs", runner.run_plan(list("abcdef"), {}, 8))
    return 0


if __name__ == "__main__":
    sys.exit(main())
