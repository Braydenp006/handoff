"""the Run view's state: one brief, one plan, one streamed core run."""

import os
import subprocess
import tempfile
import threading
import time

from . import paths
from .core import brief_candidates


# A run streams into memory; keep the tail only, so a chatty worker cannot grow
# this process without bound.
LOG_LINES = 4000


def new_run(initial=""):
    return {
        "stage": "select", "briefs": brief_candidates(initial), "index": 0,
        "plan": None, "plan_error": "", "log": [], "code": None,
        "proc": None, "log_path": "", "started": 0.0, "ended": 0.0,
        "abort_armed": False, "reloaded": True, "argv": [], "label": "",
    }


def start_core(state, run, argv, label, tmpdir=None):
    """Start the core with exactly these arguments, and follow its output.

    Shared by the Run view (`handoff <brief>`) and the Benchmarks view
    (`handoff benchmark <brief> --workers ...`), so there is one child-process
    path and one log reader. The child writes to a file rather than a pipe on
    purpose: quitting the TUI must not kill a worker halfway through a worktree,
    and a pipe would start failing the moment the reader goes away. No flag is
    invented here: `argv` is the command the confirmation screen showed.
    """
    run.update({"stage": "running", "log": [], "code": None, "started": time.time(),
                "ended": 0.0, "abort_armed": False, "reloaded": False,
                "argv": list(argv), "label": label or " ".join(argv)})

    handle, log_path = tempfile.mkstemp(prefix="handoff-tui-", suffix=".log",
                                        dir=tmpdir)
    run["log_path"] = log_path
    exe = os.path.join(paths.bin_dir(), "handoff")
    try:
        sink = os.fdopen(handle, "w")
        proc = subprocess.Popen([exe, *argv], stdout=sink,
                                stderr=subprocess.STDOUT, text=True,
                                cwd=os.getcwd(), start_new_session=True)
    except OSError as exc:
        run.update({"stage": "done", "code": 127, "ended": time.time(),
                    "log": [f"could not start {exe}: {exc}"]})
        return
    run["proc"] = proc

    def reader():
        pending = ""
        try:
            with open(log_path, "r", errors="replace") as fh:
                while True:
                    chunk = fh.read()
                    if chunk:
                        pending += chunk
                        parts = pending.split("\n")
                        pending = parts.pop()
                        run["log"].extend(parts)
                        if len(run["log"]) > LOG_LINES:
                            del run["log"][: len(run["log"]) - LOG_LINES]
                        continue
                    if proc.poll() is not None:
                        break
                    time.sleep(0.15)
        finally:
            run["code"] = proc.wait()
            run["ended"] = time.time()
            run["stage"] = "done"

    run["thread"] = threading.Thread(target=reader, daemon=True)
    run["thread"].start()


def run_brief(state, tmpdir=None):
    """The Run view's one action: `handoff <brief>`, verbatim."""
    run = state["run"]
    brief = run["briefs"][run["index"]]
    start_core(state, run, [brief], f"handoff {brief}", tmpdir)


def bench_runs(state):
    """Every core process the Benchmarks tab has in flight.

    Marking two pairs starts two core processes, so the tab no longer has one
    `run`: `multi` holds one entry per pair and each carries its own run. The
    single `run` is still read for a sweep planned through `b`, which starts
    one process and no `multi` entry.
    """
    bench = state.get("bench") or {}
    runs = [entry.get("run") for entry in bench.get("multi") or [] if entry.get("run")]
    if runs:
        return runs
    run = bench.get("run")
    return [run] if run else []


def run_is_busy(state):
    """True while any action (a run, a sweep, a pair) is still in flight."""
    slots = [state.get("run")] + bench_runs(state)
    return any((slot or {}).get("stage") == "running" for slot in slots)


def busy_label(state):
    """What is running, in the words of the command that started it."""
    for slot in [state.get("run")] + bench_runs(state):
        if slot and slot.get("stage") == "running":
            return slot.get("label") or ""
    return ""


def run_log_lines(run, state):
    """The tail of the log, unless the user scrolled up."""
    log = run.get("log") or []
    if not log:
        return ["    (no output yet)"]
    avail = max(1, (state or {}).get("rows", 20))
    offset = (state or {}).get("offset", 0)
    end = max(0, len(log) - offset)
    start = max(0, end - avail)
    return ["    " + line for line in log[start:end]]
