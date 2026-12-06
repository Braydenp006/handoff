"""the Run view's state: one brief, one plan, one streamed core run."""

import json
import os
import subprocess
import tempfile
import threading
import time

from . import paths
from .core import brief_candidates, handoff


# A run streams into memory; keep the tail only, so a chatty worker cannot grow
# this process without bound.
LOG_LINES = 4000


def new_run(initial=""):
    briefs = brief_candidates(initial)
    run = {
        "stage": "select", "briefs": briefs, "index": 0,
        "plan": None, "plan_error": "", "log": [], "code": None,
        "proc": None, "log_path": "", "started": 0.0, "ended": 0.0,
        "abort_armed": False, "reloaded": True, "argv": [], "label": "",
        "default_action": None,
        # The select screen is two columns of fold-down sections: `col` is the
        # one with the cursor, `cursor` its row in each, `opened` the sections
        # (and benchmark categories) that are unfolded.
        "col": 0, "cursor": [0, 0],
        "opened": ["benchmarks", "tools", "recent"],
    }
    # A long list of briefs would push the benchmarks off the screen: it
    # starts folded then, and its head says how many it holds.
    if len(briefs) <= 8:
        run["opened"].insert(0, "briefs")
    # The cursor starts on the newest brief, so 4 then enter plans it.
    if briefs and "briefs" in run["opened"]:
        run["cursor"][0] = 1
    return run


def new_defaults():
    """The `default briefs` section's state, before anything is loaded."""
    return {"rows": [], "error": "", "loaded": False}


def briefs_index():
    """The shipped briefs, from the core: `handoff briefs --json`."""
    code, out, err = handoff("briefs", "--json", timeout=60)
    if code != 0 or not out.strip():
        return [], (err.strip() or f"handoff briefs exited {code}")
    try:
        doc = json.loads(out)
    except json.JSONDecodeError as exc:
        return [], f"briefs is not JSON: {exc}"
    return doc.get("briefs") or [], None


def load_defaults(state):
    """Fill the default-briefs section. Cheap: one core call, no worker."""
    defaults = state.setdefault("defaults", new_defaults())
    rows, err = briefs_index()
    defaults.update({"rows": rows, "error": err or "", "loaded": True})
    return defaults


def run_rows(state, col):
    """One column of the Run tab, as the rows the cursor walks.

    Left: this repo's briefs, the shipped benchmarks folded by category, and
    the tool briefs. Right: the runs in usage.csv and the sweeps this repo has
    stored. A section head is a row too, so enter folds it like any other.
    """
    run = state.get("run") or {}
    opened = run.get("opened") or []
    rows = []

    def head(key, title, count):
        rows.append({"kind": "head", "key": key, "open": key in opened,
                     "label": f"{title} ({count})", "depth": 0})
        return key in opened

    if col == 0:
        briefs = run.get("briefs") or []
        if head("briefs", "this repo's briefs", len(briefs)):
            rows += [{"kind": "brief", "path": p, "label": p, "depth": 1} for p in briefs]
        shipped = (state.get("defaults") or {}).get("rows") or []
        fixtures = [r for r in shipped if r.get("kind") == "benchmark"]
        if head("benchmarks", "benchmarks", len(fixtures)):
            rows.append({"kind": "suite", "name": "all", "depth": 1,
                         "label": f"all ({len(fixtures)} benchmark(s))"})
            categories = {}
            for r in fixtures:
                categories.setdefault(r.get("category") or "?", []).append(r)
            for name, items in categories.items():
                key = "cat:" + name
                rows.append({"kind": "suite", "name": name, "key": key, "depth": 1,
                             "open": key in opened,
                             "label": f"{name} ({len(items)} benchmark(s))"})
                if key in opened:
                    rows += [{"kind": "bench", "row": r, "depth": 2,
                              "label": f"{r.get('name')}  {r.get('difficulty') or ''}"}
                             for r in items]
        tools = [r for r in shipped if r.get("kind") != "benchmark"]
        if head("tools", "tools", len(tools)):
            rows += [{"kind": "tool", "row": r, "depth": 1,
                      "label": f"{r.get('id')} · {r.get('command')}"} for r in tools]
    else:
        recent = (((state.get("doc") or {}).get("usage") or {}).get("recent")) or []
        if head("recent", "previous runs", len(recent)):
            rows += [{"kind": "past", "item": r, "depth": 1} for r in recent]
        sweeps = (state.get("bench") or {}).get("list") or []
        if head("sweeps", "sweeps found", len(sweeps)):
            rows += [{"kind": "sweep", "item": i, "depth": 1} for i in sweeps]
    return rows


def default_command(row, action):
    """The core command a default row means, as argv.

    `try` is one shipped fixture through the ordinary run path; `validate` runs
    the fixture's own check twice and asks no worker, so it spends nothing.
    """
    bench_id = (row or {}).get("id") or ""
    if action == "validate":
        return ["benchmark", "validate", bench_id]
    return ["benchmark", "try", bench_id, "--repeat", "1"]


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
