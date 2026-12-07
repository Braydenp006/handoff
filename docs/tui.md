# The management interface

[← back to the README](../README.md)

## Management interface

```bash
handoff                       # the TUI, on a terminal
handoff status                # the same facts, as text or --json
handoff-tui --dump overview   # one frame, no terminal (tests, pipes)
handoff-tui --dump workers --width 60   # how it reflows on a narrow terminal
handoff-tui --plan .handoff/task.md     # the plan Run would ask you to confirm
handoff-tui --dump run                  # briefs, benchmarks, tools | previous runs, sweeps
handoff-tui --dump models               # per worker:model numbers and the picks
```

```text
 1 Overview   2 Workers   3 History   4 Run   5 Models   6 Planned

  SYSTEM ──────────────────────────────────────────────────────────────
    repo          /home/you/app                config        valid · default agy
    branch        master (uncommitted work)    worktrees     2 (1 with uncommitted work)
    workers       agy vibe opencode            doctor        OK: 19 passed, 0 failed

  WORKERS ─────────────────────────────────────────────────────────────
    worker      state          provider   model        runs  pass  cost
    ──────────  ─────────────  ─────────  ───────────  ────  ────  ────
    * agy       ready          google     gemini-4-h…    12   83%  $0.42
      copilot   not on PATH    github     default         -     -     -
      vibe      ready          mistral    default         3   67%  $0.00

  QUOTA ───────────────────────────────────────────────────────────────
    worker    left                  %   window  resets in    pace   reading
    ────────  ────────────────────  ───  ──────  ───────────  ─────  ───────────
    claude    ────────────────────  n/a  weekly  rolled over  -      5d ago
    codex     █████████████░░░░░░░  63%      5h  12h 35m      34%    live
    codex     ██░░░░░░░░░░░░░░░░░░  12%  weekly  5d 0h        117%   live
    agy       ────────────────────  -         -  -            -      no quota source
    pace = the used% this window is heading for at its reset, at the rate of the reading above
    · green comfortable (under 85%) · yellow tight to on time (85-105%) · red over 105%

  USAGE ───────────────────────────────────────────────────────────────
    worker  model             runs  pass  median tok  took  cost
    ──────  ────────────────  ────  ────  ──────────  ────  ────
    agy     gemini-4-hydro…     12   83%      420.1K    3m  $0.42
    vibe    mistral-small        3   67%      118.4K    1m  $0.00

    15 run(s) · 12 passed · 3 failed · 80% · cost $0.42
```

The rule from the design document is that the interface owns no logic. Every
view renders `handoff status --json`; every action is a CLI call:
`w` the setup screen, `W` the line-based wizard, `d` doctor, `p` prune, `r` refresh, and —
for worker management — `handoff config`, which is the only thing that writes
`.handoff.json`. Nothing can drift, and `handoff status` stays useful on its own
for scripts and CI.

There is no settings tab. The facts it showed are in the setup screen's first
stage (repo, config path, setup state, currency, prices, doctor), and the values
it let you read are in its Execution stage, next to a line saying what each one
does — read where you change it, not somewhere else. The setup screen's
Settings stage picks the colour theme (`default`, `high-contrast`,
`colour-blind`: blue against orange, never red against green, or `mono`), saved
as the machine setting `ui.theme` and applied on the next frame. The named
palettes (tokyo-night, gruvbox, dracula, nord, solarized, catppuccin, monokai,
one-dark, fruit-salad) paint their own background; the stage's last row,
**background**, switches any of them to the terminal's own background and text
colour, keeping only the theme's accents (`ui.background terminal`). Both preview
live as the cursor moves.

**Mouse.** The wheel scrolls any view; a click selects a row (Workers, History,
Models, either Run column) or switches tab on the bottom bar, and the row under
the pointer is underlined. The arrow keys still move the selection, and the view
scrolls to keep the selected row on screen.

**Usage stops.** A run that stopped because the worker ran out of usage (a free
quota, a plan limit, a 429 from any provider) never ran the task, so it counts as
neither a pass nor a fail: pass rates, categories and
picks leave it out, the Models tab lists it under *why runs fail* as `free
quota`, and History marks it `QUOTA`.

**Overview** is the landing screen and carries system, workers, quota and usage
together, because those are the four things a first look is for. The quota rows
draw `handoff quota`'s own numbers — a bar, the percentage used, the reset
countdown and the pace (where this reading lands at the reset, coloured by band
rather than by what is left) — and refresh themselves while the screen is open. A worker's
row already merges its usage; a run's row is one line in *recent*, and the whole
log is one keypress away in History.

It opens on **tokens saved**: the tokens passed runs on cheaper workers took
instead of claude, summed across every repo on this machine (benchmark suites
excluded), from `handoff-report --global`, which merges each repo's `usage.csv`
using the repos the machine ledger (`~/.local/state/handoff/spend.csv`) names.

**This repo or every repo.** Overview's usage section, Workers' stats and History
show this repo's runs inside a repo and every repo's outside one; the line under
each section says which. `g` switches between the two. In History's global view a
repo column appears and `v` (review) is refused: a review runs in its own repo.
Models and its recommendations always read every repo, benchmark suites
included, so each run anywhere improves the picks everywhere.

**Workers** is where a worker is configured, not just described. Pick a row and:

| key | does | runs |
| --- | --- | --- |
| `d` | make it the default worker | `handoff config set default_worker <name>` |
| `e` | enable / disable it (a disabled worker is refused by a run) | `handoff config enable\|disable <name>` |
| `m` | set or clear its default model | `handoff config set workers.<name>.default <value>` |
| `M` | switch to the next model in its list | `handoff config set workers.<name>.default <id>` |
| `a` | add it to the config | `handoff config add-worker <name>` |
| `x` ×2 | remove it from the config (the adapter file stays) | `handoff config remove-worker <name>` |

Credentials are never copied: authentication lives in the worker's own CLI, and
handoff does not store it. A quota probe (`quota.mode=live`, and only then) reads
that CLI's own stored token in-process to ask the provider what is left; it is
never printed, logged or written anywhere.

**Run** is the view that spends anything. It is two columns of fold-down
sections: on the left **this repo's briefs** (`.handoff/*.md`, newest first; folded
when there are more than 8), **benchmarks** (`all`, then one row per category,
each unfolding with `space` into its fixtures) and **tools** (the review); on
the right **previous runs** (usage.csv) and **sweeps found** (stored sweeps).
The highlighted row is described under the columns. `j`/`k` move, `h`/`l`
switch column, `space` folds, and `enter` acts on the row:

- a brief: the three steps below; `b` sweeps it across every ready worker;
- `all` or a category: pick a worker:model (or mark up to three with `space`),
  see the core's `--dry-run`, `y` runs the preset with 3 samples each;
- a fixture: one sample of it (`benchmark try`), and `v` validates its check;
- the review tool: `handoff review` on the branch picked under previous runs
  (the newest one if none was), dry run first; `v` on a previous run does the
  same for that run;
- a sweep: its matrix is drawn under the columns.

A brief runs in three steps:

1. pick it (or `f` to type a path);
2. see the plan — not a plan written here, but the core's own
   `handoff <brief> --dry-run --json`: branch, worktree, worker and model,
   limits, forbidden paths, and any preflight warnings;
3. press `y`. Anything else cancels and spends nothing.

Then the core's output is streamed into the view while the worker runs, the
verdict (`PASS`/`FAIL` plus the exit code) is shown when it ends, and status is
reloaded so the run appears in Overview, History and Usage. The command is
exactly `handoff <brief>`: the TUI adds no flag, and cannot commit, prune or
force anything. Quitting mid-run does not kill the worker — its output goes to a
log file, so the run finishes and the artifacts land where the CLI would put
them.

**Models** is every worker:model any repo's usage.csv has measured — runs, passes, pass
rate, median tokens, cache reads, median time, cost and cost per run — with the
picks those numbers support above it: most reliable, fastest that passes,
fewest tokens, cheapest per run, and any to avoid. A pick needs 3 runs of the
same pair (one preset run) and "passes" means 80% or more; rows with fewer runs
are shown dim and never picked. **Best per category** splits the same numbers
by the brief's `Category:` line (recorded per run in `usage.csv`; a brief
without one is `general`): the pick for each category needs 3+ runs there and
is ordered by pass rate, then cost per passed run, then median time. `j`/`k`
walk the categories and models; on a category `s` writes
`routing.<category> = <pick>` through `handoff config`, and `x` clears it. A
run of a brief in that category then uses that worker and model unless
`--worker` says otherwise (the plan shows `(routing.ui -> vibe:…)`). Nothing is
routed until you press `s`. On a model, the detail shows its record week by
week and per category.
`m` on a model plans the samples it has not run yet (`benchmark --suite all
--missing`): the core's own dry run says how many fixtures and runs that is, the
Run tab shows it, and nothing starts until you press `y`. Models you configured
but never ran are rows at the bottom of the tab, so a new model can start from
nothing. When nothing is missing the tab says so and does not switch.

Each model's row says, in plain words: how often it passes and the range the
true rate likely sits in (`86% (69–95)`: a 95% Wilson interval, wide on few
runs), what a success costs counting the failed attempts (`466K · 1m`), why
its runs fail (`3 turn limit, 1 check`, from usage.csv's `stop` column), and
how its merges went (`2/6 clean`). The last comes from
`handoff mark <branch> clean|fixed|rejected [note]`, which records how a run's
diff fared at review in `.handoff/marks.csv` (the newest mark per branch
counts; `handoff mark --list` shows them): acceptance passing is not the same
as a diff that merges without fixes. "Most reliable" ranks by the low end of
the range, so four lucky runs do not outrank thirty steady ones, and "avoid"
needs the whole range below 50%. Configured models with no runs are listed
underneath, then the newest stored sweep (or the one picked in Run), read
through `handoff benchmark show --json`. It is the same table the CLI prints —
pass rate, median time, median tokens, cost (`-` when the worker
reported none) and the `usage.csv` cross-check per row — because nothing is
recomputed in python:

```text
  RECOMMENDATIONS ─────────────────────────────────────────────────────
    most reliable        vibe:deepseek-v4-1-flash-1017   86% of 23 runs
    fastest that passes  vibe:deepseek-v4-1-flash-1017   32s median, 86% of 23 runs
    avoid                vibe:zai-glm-5-3                 25% of 4 runs

  20261203T052802Z-restyle-conflict-screen ────────────────────────────
    brief         .handoff/task.md               base     6d6de49 · repeat 1
    ran           4/4 samples · 3 passed         failed   1
    cost          -

    worker  model  n  pass  median  tokens  cost   ledger
    ──────  ─────  ─  ────  ──────  ──────  ─────  ──────
    agy     pro    1   1/1      41s    18204  -      agrees
    vibe    small  1   0/1      17s     7830  $0.01  agrees
```

`b` on a brief in Run plans a new sweep: the core resolves every combination
(`handoff benchmark <brief> --workers ... --dry-run`), the screen shows the
command and the samples it would run, and only `y` starts it. The workers it
sweeps are the installed, ready and enabled ones — a fact from `status`, not a
choice made here — each with the model it is configured with. `esc` cancels and
spends nothing.

The estimate half of savings, worker recommendations and the marketplace are
listed in the **Planned** view with the manual workaround for each, so an unbuilt
section cannot look finished. Setup is not there any more: it is `handoff init`,
and prices are `handoff prices`.

**Look and feel.** The layout is drawn for the width it is given: wide terminals
get two facts per row and every column; narrow ones drop whole columns from the
right rather than cutting a number in half. Colour is the terminal's own — the
default background is never overridden, only the eight ANSI foreground colours
the user's theme defines are used, `NO_COLOR=1` turns colour off, and
`HANDOFF_ASCII=1` swaps the box-drawing characters for plain ASCII on a console
that cannot show them. `--dump` output is always plain text, so tests and pipes
see exactly what the screen shows minus the styling.

**Both long scripts are split by responsibility.** `bin/handoff` is 80 lines of
path resolution and a `main` that calls the subcommand table; the core lives in
`lib/handoff/`, one file per command, with the run path as one function per stage
(resolve the worker, load its adapter, preflight, prepare the worktree, run the
rounds, assess, record, report). `bin/handoff-tui` is a 29-line entry point; the
interface lives in `lib/tui/`, one module per concern, and the terminal is a
`Screen` class with one method per job. The module split adds no dependency:
bash + jq on the plugin path, and the python3 + `curses` the interface already
needed.

**Stack note.** The design proposed Python + Textual; this uses python3 stdlib
`curses`. Textual contradicts the design's own requirement that a plugin-only
user must not need it installed, and adds a pip step; `curses` needs nothing
beyond the python3 already on the machine. The whole design, with a status table
of what is built, is in [`docs/forme/TUI-DESIGN.md`](forme/TUI-DESIGN.md).
