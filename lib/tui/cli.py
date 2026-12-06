"""argument handling for the entry point."""

import json
import os
import sys

from .style import strip_marks
from .core import plan, plan_lines, status
from .run import load_defaults, new_run
from .bench import bench_fetch, new_bench
from .views import RENDER, render, session_banner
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
        if view == "models":
            state = {"bench": dict(new_bench(), **bench_fetch(), at=1.0)}
        if view == "run":
            # The shipped briefs and the stored sweeps are core calls, and a
            # dump has no loop to make them in: read them here, through the same
            # functions the screen uses, so the frame a test reads is the frame
            # the tab draws. A dump is not a window, so every row is printed.
            state = {"doc": doc, "rows": 1000, "run": new_run(), "defaults": load_defaults({}),
                     "bench": dict(new_bench(), **bench_fetch())}
        lines = strip_marks(render(doc, view, width, state))
        if view != "setup" and doc is not None:
            # The bar the screen draws under its title, so a dump shows it too.
            lines.insert(0, session_banner(doc, width)[1].rstrip())
        print("\n".join(lines))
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

Every view renders the core, never its own arithmetic: they render
`handoff status --json`, and Run also lists `handoff briefs --json` and the
sweeps from `handoff benchmark list/show --json`. Models (tab 5) is usage.csv
per worker:model and the picks those numbers support (3+ runs, 80%+ passing).

Keys: 1-6 or ←/→ switch views · ↑/↓ move · r refresh · d doctor · p prune ·
? what is not built. In Overview: h turns the session hint (Claude plans and
delegates through handoff) on or off. In Overview, Workers and History: g
switches between this repo's runs and every repo's. In Run: two columns of fold-down sections (this repo's briefs,
benchmarks by category, tools | previous runs, sweeps found); j/k move, h/l
switch column, space folds, enter runs the row (a category is a preset: pick a
worker:model, confirm, y runs it), v validates a benchmark's own check or
reviews a run, b sweeps a brief across the ready workers. In Workers: d default,
e enable/disable, m model, a add, x remove from the config. The mouse works too:
the wheel scrolls, a click selects a row or a tab. Colour themes: w, Settings.
"""
