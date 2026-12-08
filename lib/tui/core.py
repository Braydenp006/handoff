"""the only door to the core: `handoff <subcommand>`, no fact invented here."""

import json
import os
import subprocess

from . import paths


def handoff(*args, timeout=180):
    """Run the CLI. One entry point means one implementation (design principle 2)."""
    exe = os.path.join(paths.bin_dir(), "handoff")
    try:
        done = subprocess.run(
            [exe, *args], capture_output=True, text=True, timeout=timeout,
            cwd=os.getcwd(),
        )
        return done.returncode, done.stdout, done.stderr
    except FileNotFoundError:
        return 127, "", f"{exe} not found"
    except subprocess.TimeoutExpired:
        return 124, "", f"{' '.join(args)} timed out after {timeout}s"


def handoff_live(*args):
    """Run the CLI with the terminal attached, and wait for it.

    Only the setup wizard needs this: it asks questions and reads the answers
    from the same terminal the interface is using, so the core must own stdout,
    stderr and stdin while it runs. Everything else stays captured and parsed.
    """
    exe = os.path.join(paths.bin_dir(), "handoff")
    try:
        return subprocess.call([exe, *args], cwd=os.getcwd())
    except FileNotFoundError:
        return 127


def stop_sweeps(target=""):
    """Stop a running sweep (or every one when target is empty); returns (ok, message)."""
    code, out, err = handoff("benchmark", "stop",
                             *([str(target)] if target else []), timeout=30)
    lines = [line.strip() for part in (out, err) for line in part.splitlines()
             if line.strip()]
    message = "; ".join(lines)
    if message.startswith("error: "):
        message = message[len("error: "):]
    if not message:
        message = f"handoff exited {code}"
    return code == 0, message


def status():
    code, out, err = handoff("status", "--json")
    if code != 0 or not out.strip():
        return None, (err.strip() or f"handoff status exited {code}")
    try:
        return json.loads(out), None
    except json.JSONDecodeError as exc:
        return None, f"status is not JSON: {exc}"


def plan(brief):
    """The core's own resolution. Re-deriving a plan here is how numbers drift."""
    code, out, err = handoff(brief, "--dry-run", "--json")
    if code != 0:
        return None, (err.strip() or out.strip() or f"handoff exited {code}")
    try:
        return json.loads(out), None
    except json.JSONDecodeError as exc:
        return None, f"plan is not JSON: {exc}"


def brief_candidates(extra=""):
    """A brief the caller named, plus the ones this repo keeps in .handoff/.

    Newest first, because the brief you just wrote is the one you mean to run.
    Nothing here decides whether a file *is* a brief: the core does that, and
    `--dry-run` says so in one line ("no Scope: line" and friends).
    """
    out = [extra] if extra else []
    try:
        names = os.listdir(".handoff")
    except OSError:
        names = []
    found = []
    for name in names:
        path = os.path.join(".handoff", name)
        if name.endswith(".md") and os.path.isfile(path):
            try:
                found.append((os.path.getmtime(path), path))
            except OSError:
                found.append((0.0, path))
    found.sort(key=lambda item: (-item[0], item[1]))
    return out + [path for _mtime, path in found]


def plan_lines(brief, doc):
    """What the confirmation screen shows: the resolved plan, in the plan's words."""
    if doc is None:
        return []
    limits = doc.get("limits") or {}
    cont = doc.get("continue") or {}
    if doc.get("revision"):
        branch_state = "revision of an existing branch"
    elif doc.get("branch_exists"):
        branch_state = "existing branch, new run"
    else:
        branch_state = "new branch"
    limits_text = f"{limits.get('worker_s', '?')}s worker, {limits.get('accept_s', '?')}s acceptance"
    if doc.get("worker") == "vibe":
        limits_text += f", {limits.get('max_turns', '?')} turns, ${limits.get('max_price', 0):.2f}"
    warnings = doc.get("preflight_warnings") or []
    return [
        f"repo          {doc.get('repo') or '-'}",
        f"brief         {brief}",
        f"branch        {doc.get('branch') or '-'}  ({branch_state})",
        f"worktree      {doc.get('worktree') or '-'}",
        f"worker        {doc.get('worker') or '-'} ({doc.get('model') or 'default model'})"
        + (f"  effort {doc['effort']}" if doc.get("effort") else ""),
        f"limits        {limits_text}",
        f"continue      {cont.get('rounds', 0)} resume round(s), {cont.get('budget_s', '?')}s total",
        f"forbidden     {doc.get('forbidden_paths', 0)} path(s)",
        f"commit        {'yes, on the handoff branch' if doc.get('commit') else 'no, left for you to review'}",
        f"acceptance    {doc.get('acceptance') or '-'}",
        ("preflight     " + (f"{len(warnings)} warning(s): " + "; ".join(warnings)
                             if warnings else "no warnings")),
    ]
