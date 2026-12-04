"""argument handling for the entry point."""

import json
import os
import sys
import time

from .style import strip_marks
from .core import plan, plan_lines, status
from .run import load_defaults
from .bench import bench_fetch
from .views import RENDER, render
from .screen import interactive


def main(argv):
    if "--json" in argv:
        doc, err = status()
        if doc is None:
            print(json.dumps({"error": err}))
            return 1
        print(json.dumps(doc, indent=2))
        return 0
    if "--plan" in argv:
        try:
            brief = argv[argv.index("--plan") + 1]
        except IndexError:
            print("error: --plan needs a brief", file=sys.stderr)
            return 2
        if not os.path.isfile(brief):
            print(f"error: no such brief: {brief}", file=sys.stderr)
            return 2
        resolved, err = plan(brief)
        if resolved is None:
            print(err, file=sys.stderr)
            return 1
        print("\n".join(plan_lines(brief, resolved)))
        return 0
    if "--dump" in argv:
        try:
            view = argv[argv.index("--dump") + 1].lower()
        except IndexError:
            print("error: --dump needs a view: " + ", ".join(RENDER), file=sys.stderr)
            return 2
        if view not in RENDER:
            print("error: unknown view " + view, file=sys.stderr)
            return 2
        width = 100
        if "--width" in argv:
            try:
                width = max(40, int(argv[argv.index("--width") + 1]))
            except (IndexError, ValueError):
                print("error: --width needs a number", file=sys.stderr)
                return 2
        doc, err = status()
        state = None
        if view == "setup":
            # A dump can show any stage: the screen is a form, and a test wants to
            # see the one that lists models, not only the first.
            stage = 0
            if "--stage" in argv:
                try:
                    stage = max(0, int(argv[argv.index("--stage") + 1]) - 1)
                except (IndexError, ValueError):
                    print("error: --stage needs a number", file=sys.stderr)
                    return 2
            state = {"setup_stage": stage}
        if view == "run":
            # The `default briefs` section is a core call, and a dump has no loop
            # to make it in: read it here, through the same function the screen
            # uses, so the frame a test reads is the frame the tab draws.
            state = {"defaults": load_defaults({})}
        if view == "benchmarks":
            # A dump is one frame with no loop behind it, so the sweeps are read
            # here — through the same two calls the screen uses.
            # bench_fetch's own dict, not a copy of four of its keys: the tab
            # grew a `suites` field, and unpacking a fixed tuple meant this
            # dump raised ValueError and took the whole suite with it.
            loaded = bench_fetch()
            state = {"bench": dict(loaded, **{
                "at": time.time(), "stage": "browse", "workers": [], "briefs": [],
                "index": 0, "brief": "", "plan": None, "plan_error": "",
                "run": None, "pairs": [], "pair_index": 0, "marks": [],
                "multi": [], "opened": [], "models": {}, "models_error": "",
                "suite": "all", "suite_models": [], "suite_dry": None,
                "suite_error": "", "preset": "all", "row": 0})}
        print("\n".join(strip_marks(render(doc, view, width, state))))
        return 0 if doc is not None else 1
    if {"-h", "--help"} & set(argv):
        print(USAGE)
        return 0

    # A bare path is the brief Run starts on; nothing else is accepted, because
    # every other flag would duplicate core behaviour here.
    loose = [a for a in argv if not a.startswith("-")]
    brief = ""
    if loose:
        if not os.path.isfile(loose[0]):
            print(f"error: no such brief: {loose[0]}", file=sys.stderr)
            return 2
        brief = loose[0]
    # --first-run is how `handoff` opens on a machine with no setup yet: the
    # wizard first, then the interface in the same curses session, so the
    # terminal is set up once and a keystroke is never lost between the two.
    setup = "--setup" in argv or "--first-run" in argv
    setup_only = setup and "--first-run" not in argv
    if not sys.stdin.isatty() or not sys.stdout.isatty():
        print("handoff-tui needs a terminal. Try: handoff-tui --dump overview, "
              "or handoff-tui --plan BRIEF", file=sys.stderr)
        return 2
    if os.environ.get("TERM", "") in ("", "dumb"):
        print("handoff-tui needs a real terminal: TERM is "
              f"{os.environ.get('TERM') or 'unset'}. Try: handoff-tui --dump overview",
              file=sys.stderr)
        return 2
    interactive(brief, setup=setup, setup_only=setup_only)
    return 0


USAGE = """handoff-tui — the management interface for handoff.

Deliberately dumb: it renders `handoff status --json` and shells out to
`bin/handoff` for every action. It never runs a worker, computes a cost, reads
git or edits the config on its own, so the TUI cannot drift from the CLI
(design doc, principle 2). Worker management goes through `handoff config`.

Stack is the stdlib only (curses). A plugin-only user never needs this file, and
a TUI user needs no pip install — the design requires both.

Colour is the terminal's own: the default background, and the eight ANSI colours
the user's theme defines. No background is ever set, `NO_COLOR` turns it off, and
`--dump` output is always plain text.

Usage:
    handoff-tui              interactive
    handoff-tui --setup      the setup wizard alone; q closes it
    handoff-tui --first-run  the setup wizard, then the interface
    handoff-tui <brief>      interactive, with that brief preselected in Run
    handoff-tui --plan BRIEF print the plan Run would ask you to confirm
    handoff-tui --dump VIEW [--width N] [--stage N]
                             (setup: stage 1..5)
                             print one frame as text (tests, pipes, no TTY)
    handoff-tui --json       print the status object it would render

Usage left is drawn from `handoff quota` (the core, never a guess here): a bar,
the percentage left and when each window resets, on tab 1 and for the selected
worker on tab 2.

Every view renders the core, never its own arithmetic: five of them render
`handoff status --json`, and the fifth, Benchmarks, renders
`handoff benchmark list --json` and `handoff benchmark show --json` — the sweeps
this repo has run, and the selected one as a matrix of workers × models with pass
rate, median time, tokens and cost (`-` when the worker reported none), each row
checked against usage.csv by the core.

Keys: 1-6 or ←/→ switch views · ↑/↓ move · r refresh · d doctor · p prune ·
? what is not built. In Run: enter resolves the plan, y runs it; J/K move in
`default briefs` (the fixtures handoff ships), enter plans one of them and v
validates its own check without asking a worker. In Workers:
d default, e enable/disable, m model, a add, x remove from the config. In
Benchmarks: ↑/↓ picks a sweep, b plans one (choose a brief, enter resolves the
core's --dry-run plan, y sweeps with the ready workers), esc cancels.
"""
