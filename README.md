# handoff

Hand a scoped, mechanical coding task to a cheaper worker model. Claude writes
the brief and reviews the diff; the worker reads the repo, edits files and runs
the acceptance command. The harness creates a branch, snapshots the tree, runs
the worker headless and checks what changed.

## Install

### As a Claude Code plugin

In a Claude Code session:

```text
/plugin marketplace add Braydenp006/handoff
/plugin install handoff@handoff-harness
```

Or do both in one step (Claude Code 2.1.275 or later):

```text
/plugin install handoff --marketplace Braydenp006/handoff
```

Claude Code puts the plugin's `bin/` directory on the Bash tool's `PATH`, so
`handoff` and `handoff-report` work with no install script. The plugin command
is namespaced as `/handoff:handoff`.

Restart Claude Code after installing, or run `/reload-plugins`. The plugin is
Claude Code only: plugins with a top-level `bin/` directory are not installed on
claude.ai or in Cowork, which is fine because the worker CLIs run locally.

### Plan and delegate, in every session

The plugin ships a `SessionStart` hook (`hooks/hooks.json` →
`bin/handoff-session-hint`). It adds a short note to every Claude Code session:
treat a coding request as something to plan and split into handoff briefs; if
the request is not structured enough for briefs yet, say so *before* writing
code and plan it first; write code directly only where it is critical, and say
why. In a git repo with no `.handoff.json`, it also tells Claude to offer
`handoff init --yes` (and to run it only once you agree).

It is on by default. Turn it off per machine with
`handoff config --user set session.hint false`, or press `h` on the TUI's
Overview, where the `claude` row shows which way it is set.

A shell install (below) does not register hooks. To get the same note without
the plugin, add this to `~/.claude/settings.json`, using your checkout's path:

```json
{"hooks": {"SessionStart": [{"hooks": [{"type": "command",
  "command": "/path/to/handoff/bin/handoff-session-hint"}]}]}}
```

### In your shell

```bash
./install.sh
```

This symlinks:

- `~/.local/bin/handoff` → `bin/handoff`
- `~/.local/bin/handoff-report` → `bin/handoff-report`
- `~/.claude/commands/handoff.md` → `commands/handoff.md`

Override the destinations with `HANDOFF_BIN_DIR` and `CLAUDE_COMMANDS_DIR`.
This gives you the shorter `/handoff` command and the binaries in your own
terminal. Restart Claude Code after installing. To avoid a permission prompt,
add `Bash(handoff:*)` and `Bash(handoff-report:*)` to the repo's
`.claude/settings.json` allow list.

### Requirements

- `bash`, `git` and `jq`
- `curl` — for the live quota probes (claude's usage endpoint, Mistral's billing
  budget, OpenRouter's credits); `--local` needs none of it
- `timeout` from GNU coreutils (standard on Linux)
- `python3` — only for the management interface (`handoff` with no arguments).
  The plugin never needs it.
- one worker CLI on `PATH`: `agy`, `vibe`, `copilot` or `opencode`

Optional, and only for one thing each:

| optional | why you would want it | how |
| --- | --- | --- |
| `antigravity-usage` (+ Node) | agy's quota row: its bar, the plan credits left and the reset | `npm install -g antigravity-usage` then `antigravity-usage login` (or just run Antigravity in your IDE) |

Nothing else is a dependency. A missing optional tool is a stated gap in the
row it would have filled, never a failed run.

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
does — read where you change it, not somewhere else.

**Overview** is the landing screen and carries system, workers, quota and usage
together, because those are the four things a first look is for. The quota rows
draw `handoff quota`'s own numbers — a bar, the percentage left, the reset
countdown and the pace (where this reading lands at the reset, coloured by band
rather than by what is left) — and refresh themselves while the screen is open. A worker's
row already merges its usage; a run's row is one line in *recent*, and the whole
log is one keypress away in History.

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
sections: on the left **your briefs** (`.handoff/*.md`, newest first; folded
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

**Models** is every worker:model usage.csv has measured — runs, passes, pass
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
of what is built, is in [`docs/TUI-DESIGN.md`](docs/TUI-DESIGN.md).

## Set up a machine and a repo

The first run of `handoff` on a terminal opens the setup screen before the
interface — one window, the wizard first and the interface when it closes, which
is what `handoff-tui --first-run` does on its own. After that it is `w`,
`handoff-tui --setup` (the wizard alone, for when that is all you want), or the
line-based `handoff init` for a pipe, a script and CI. One interview, two front
ends: the screen is a form (lists of workers and model ids, a review stage that
shows every change before it is written), and the line version asks the same
questions in words. Neither spends quota.

The form is five stages — environment, workers, models, execution, review —
drawn as one column centred in the terminal, with the row under the cursor in
reverse video. Execution holds both how a run behaves and what it may not
touch, one row per setting with a line saying what the selected one does. When
vibe is configured it also has `vibe: slim session`, which space toggles (see
"Vibe: a slimmer session" below). On
the models stage the catalogue is asked for in the background, so the stage
opens at once and fills in as each CLI answers; a CLI with no listing command
gets its instructions and a box under them to type the ids into, and they are
written exactly as `handoff config set workers.<name>.models` would.

```bash
handoff init     # the wizard: workers, models, allowances, protected paths
handoff doctor   # check everything a run assumes, in one pass
```

To walk through the wizard without touching this machine's `~/.config/handoff`,
`test/try-wizard.sh` builds a throwaway repo and points the config, cache and
state at a directory beside it: `--keep` leaves the sandbox behind so you can
poke at what was written, and `--line` runs the older interview instead of the
screen.

The seven steps are what this machine has, where claude code is, which worker
CLIs to use and their models, how a run behaves, what each allowance is, which
paths a worker may never write, and a check of the result.

The model question is answered from `handoff models`. `agy` and `opencode`
publish a catalogue, so the wizard prints it and you pick by number — several
ids if you want them, then which one is the default. The other CLIs have no
listing command (`claude models` is a prompt that spends a request), so their
adapter prints how to choose one there and the wizard takes the ids you type.
Either way the answer is written through `handoff config`, which is what the
wizard shows:

```text
 3/7  workers
  a worker is a CLI that does the edit. One adapter ships per provider;
  only the ones on PATH are offered here.

  use agy? [Y/n]:     agy offers 4 model(s):
      1. gemini-4-hydrogen-high
      2. gemini-4-hydrogen-xhigh
      3. gemini-4-hydrogen-medium
      4. gemini-4-hydrogen-low

  models to use for agy (numbers or all): 1,2
    which one should a run use by default?
      1. gemini-4-hydrogen-high
      2. gemini-4-hydrogen-xhigh
  default model for agy (number, empty = 1 = gemini-4-hydrogen-high): 2

  agy keeps its allowance in its own /usage and writes no number down.
  antigravity-usage (npm, MIT) reads the same account; without it agy's
  quota row says why it has no figure.
  install antigravity-usage now (npm install -g)? [y/N]: n
  use claude? [Y/n]: y
    handoff cannot ask claude for its models. Its adapter says how:
      claude has no listing command (typing 'claude models' sends a prompt, so
      handoff does not). In a session, /model shows what this account has and
      switches to it; from here, name the id you want:
        handoff config set workers.claude.default <id>   (passed as --model)
  model ids for claude, comma separated (empty = the CLI's own default): claude-opus-5-5

 5/7  allowances
  display currency for prices and estimates (3-letter code, empty = USD) [USD]: CAD
  = 1 USD = 1.42597 CAD   (ecb reference rate, 2026-12-04)
    press enter to use it, or type your own rate
  how many CAD per USD (empty = leave it out, so amounts stay in USD) [1.42597]:
```

Three rules hold it together. **Every answer is written as you give it**, through
`handoff config` — the only writer of either config file — so stopping at `q`
keeps what is already written and a second run asks only what is still
unanswered (an all-enter re-run leaves `/.handoff.json` byte for byte the same).
**It never asks for a credential**: each worker keeps its own login, and the
optional `antigravity-usage` helper is installed only after a `y`, with its own
`login` left to you. **It does not spend quota**: step 7 is `handoff doctor`,
which is local checks and a cached reading. The one request it may make is for
the display rate, which is published — `handoff currency` asks again at any time,
and a rate you type yourself wins.

Two config keys exist because the wizard needed them:

```bash
handoff config set forbidden "src/legacy/, vendor/"   # prefixes, repo-relative
handoff config set refuse_if_exists ".env, data/"     # must not exist before a run
```

An answer with no terminal keeps the old behaviour exactly — `handoff init` on a
pipe, in a script or in CI writes the starter `.handoff.json` and the
`.handoff/` ignore rule and asks nothing. `--yes` asks for that on a terminal,
`--wizard` asks for the questions on a pipe (the answers come from stdin, which
is how the tests drive it), `--force` replaces an existing config, and `--json`
puts one object on stdout with the interview on stderr. `HANDOFF_SKIP_WIZARD=1`
turns the first-run gate off for a scripted terminal.

`handoff doctor` prints one line per check and exits 1 if a required one fails:

```text
handoff doctor
  ✓ git                  2.56.1
  ✓ jq                   jq-1.8.2
  ✓ timeout              (GNU coreutils) 9.12
  ✓ sha256sum            share/ is hashed before and after each run
  ✓ repository           /home/you/app
  ✓ first commit         999b5a8
  ✓ config               /home/you/app/.handoff.json
  ✓ config json          valid
  ✓ default_worker       agy
  ✓ worker: agy          /usr/local/bin/agy
  ✓ numeric settings     timeouts, continue, warnings, preflight
  ✓ forbidden            3 path(s)
  ! forbidden paths      not in the tree: src/protected/
  ✓ .handoff ignored     git ignores .handoff/
  ...
DOCTOR: OK
```

It checks git, jq and GNU `timeout` (the only brake on a hung worker), that the
repo has a commit, that the config parses, that `default_worker` is a real
adapter whose binary is on `PATH`, that the numbers the script validates by hand
are numbers, that `continue.rounds` is 0–9 and the worker actually supports the
resume flag it needs, that the worker card, schema and hooks exist and are
executable, and that git ignores `.handoff/`. A `!` is a warning: a
`refuse_if_exists` path that is present, a `forbidden[]` entry that does not
exist (a typo is a path you think is protected but is not), a missing
`sha256sum` (the share/ tamper check would be off), or an old `usage.csv` header
the next run will migrate.

Failures say what to do (`missing; run: handoff init`). `--json` prints one
object with `ok`, `passed`, `failed`, `warnings` and a `checks` array, for CI:
`handoff doctor --json | jq -e .ok`.

## Per-repo config

Every repo needs a tracked `.handoff.json` at its root:

```json
{
  "forbidden": ["src/protected/", ".handoff.json"],
  "refuse_if_exists": [".env", "secrets"],
  "allow_refuse_env": "HANDOFF_ALLOW_SECRETS",
  "branch_prefix": "handoff/",
  "default_worker": "agy",
  "workers": {
    "agy": { "model": "gemini-4-hydrogen-high" },
    "vibe": {
      "model": "deepseek-v4-1-flash-1017",
      "provider": "mistral",
      "max_turns": 20,
      "max_price": 0.5
    },
    "copilot": {},
    "opencode": { "model": "zai/glm-5-3#high" }
  },
  "timeouts": { "worker": 420, "accept": 600 },
  "continue": { "rounds": 0 },
  "warnings": { "files": 25, "cache_read_tokens": 1000000 },
  "preflight": { "max_lines": 30, "max_read_only": 12 }
}
```

- `forbidden` — prefixes the worker must never change. A brief whose `Scope:`
  names one is refused; a run that touches one exits 4.
- `refuse_if_exists` — paths that must not exist while a run starts, such as
  real user data or secrets. The matching `allow_refuse_env` variable bypasses
  the check for sample data only.
- `workers` — keyed by adapter name (`agy`, `vibe`, `copilot`, `opencode`, or
  any file in `share/workers/`). `command` overrides the executable name;
  `model` is passed to the worker; `provider` names who bills it, for the usage
  log, when the adapter cannot tell; `effort`, `max_turns` and `max_price` are
  optional. `"enabled": false` keeps a worker configured but refuses to run it —
  that is what the TUI's enable/disable toggle writes, and `doctor` warns about a
  disabled default.
- `warnings` — thresholds for the "heavy run" and "large change" warnings.
- `continue` — `rounds` is how many times a capped worker may be resumed;
  `budget` is the total worker seconds across all rounds. Both can be overridden
  per run. Default: no resume rounds and a budget of
  `timeouts.worker × (rounds + 1)`.
- `preflight` — warn when a brief is longer than `max_lines` or its `Read only:`
  names more than `max_read_only` entries. `Scope:` is required, and any
  `Requires:` command is checked before branching.
- `quota` — optional, and only an **override**: an allowance is a property of the
  worker's account, so `mode` and `ttl` belong to the machine
  (`handoff config --user`, see [Quota](#quota)). Set `{"quota": {"mode":
  "local"}}` here when one repo must never probe.

Add `.handoff/` to `.gitignore`; it holds briefs, reports, `usage.csv`, the
run artifacts under `runs/<branch>/` and the worktrees under `worktrees/`.
`examples/.handoff.json` is a starting point.

Edit the file by hand, or through the one command that writes it — the TUI's
worker screen calls these, and nothing else writes the config:

```bash
handoff config                                  # show it
handoff config set default_worker vibe          # one dotted key at a time
handoff config set workers.vibe.default glm-5   # (an empty value clears it)
handoff config set workers.vibe.models glm-5,mistral-large-4-0,ministral-14b-latest
handoff config add-worker opencode --model zai/glm-5-3#high
handoff config enable vibe | handoff config disable vibe
handoff config remove-worker codex              # the adapter file stays
```

A key is never interpolated into the jq program that does the edit, values are
typed by key (a number key rejects a word), the result is parsed before it
lands, and the file keeps its permissions. `add-worker` refuses a name with no
adapter file, so a config entry cannot pretend to be an installed worker.

For students you can get copilot, and agy integration for free using your student
email. You can also pay 6 bucks a month for the student vibe subscription and get
$150 of deepseek api credits to use for flash, plus other models like glm for more
reasoning work if you need. This is the stack I use, but you can modify this to use
any workers that work better in your stack / scenario, also let me know if you find
a better deal for students :)

## Usage

Write a brief:

```markdown
# Task: restyle the conflict screen
Scope: src/screens/ConflictScreen.kt
Read only: ConflictScreen.kt, design/tokens.json
Requires: ./gradlew
Do not touch: anything outside Scope. Do not commit.
Acceptance: `./gradlew assembleDebug`
Report: files changed, tests run, uncertainties. Do not commit.
```

Then:

```bash
handoff .handoff/task.md
```

Options:

- `--worker agy|vibe|copilot`
- `--model <id>`, `--effort low|medium|high|xhigh|max`
- `--max-turns <n>`, `--max-price <usd>` (Vibe)
- `--branch <name>`, `--conversation <id>` (revision)
- `--timeout <seconds>`, `--accept-timeout <seconds>`
- `--continue-rounds <n>`, `--continue-budget <seconds>` — resume a capped
  worker (agy and vibe only)
- `--commit` (commit on the handoff branch after a passing acceptance),
  `--dry-run`
- `--sandbox` (agy), `--dirty-ok` (accepted and ignored; a run no longer needs a
  clean tree)
- `--json` — one JSON object instead of the prose report

`handoff status [--json]` prints one object describing the repo (config,
workers, git, worktrees, usage, diagnostics, setup, currency and how many models
are priced). `handoff report [--json]` is the run log, `handoff prices [--json]`
the typed price table, and `handoff currency [CODE] [--json] [--refresh]` the
display rate with the day it was published and whether it was typed or fetched.
`--dry-run` resolves the config and prints the plan without spending quota.
`--json` works with `--dry-run` too.

`handoff models [--worker NAME] [--json] [--refresh]` says what model ids a
worker CLI offers, or how to find them. Only `agy` and `opencode` publish a
catalogue (`agy models`, `opencode models`), which is cached for a day; the
others have no listing command — `claude models` is a prompt that spends a
request, `codex models` wants a terminal, copilot has no such subcommand — so
their adapter prints the command that sets the model instead. Nothing here
invents an id, no model list is shipped, and a provider that cannot be asked is
an answer rather than an error.

Two things are yours to edit in `share/model-presets.json`, because a picker that
only shows what a CLI happens to publish is unusable on a machine where the model
you want is behind an alias:

```json
{
  "free":   {"opencode": ["opencode/*-free", "opencode/big-pickle"]},
  "pinned": [{"worker": "claude", "model": "sonnet", "label": "claude sonnet"}]
}
```

- `pinned` rows are shown **above** whatever the worker publishes, so a model you
  keep using is one keystroke away even when the CLI cannot list it. Each row is a
  worker, a model id and the label the picker prints; edit the file and the next
  `handoff models` and the next picker frame show it. This is the one place a
  model id is written down by hand, and it is hand-editable on purpose.
- `free` is the rule for `models.free_only`: the ids (or `glob`s) that the free
  plan covers. With the setting on, the CLI's paid catalogue is hidden from the
  picker instead of scrolling past you, and nothing is *disabled* — every id can
  still be run by name.

```bash
handoff config set models.free_only true     # this repo
handoff config --user set models.free_only 1 # this machine
handoff config set models.presets agy:gemini-4-hydrogen-high,vibe:mistral-large-4
handoff config set models.presets ""         # empty: back to the shipped list
```

In the picker, `f` flips `models.free_only` for this repo and redraws, so the
same screen answers both questions: what the free plan covers, and everything the
worker offers.

`--continue-rounds 2` resumes a worker that stopped at a turn or time cap, in
the same session, up to two extra rounds. `--continue-budget` caps the total
worker seconds across those rounds and defaults to
`timeouts.worker × (rounds + 1)`. The harness never resumes a quota, auth,
configuration or other hard worker failure, and it runs the acceptance command
only once, after the last round. The report gains a `rounds:` line and a
`resume:` note for each resumed session; `--json` gains `rounds`.

## What a run does

1. Checks the brief before branching: `.handoff.json` resolves, `Scope:` is
   present, every `Requires:` command exists, the brief is within the lint
   limits, and `Scope:` names no forbidden path.
2. Refuses to run while any `refuse_if_exists` path is present.
3. Creates `handoff/<slug>` in its own git worktree under
   `.handoff/worktrees/` (or reuses that worktree for a revision). Your working
   tree is never switched, so two handoffs can run at once.
4. Runs the worker with `share/worker-card.md` in front of the brief and git
   hooks that refuse commit and push. With `--continue-rounds`, a worker that
   stops at a turn or time cap is resumed in the same session, up to the round
   and total-time budget; quota, auth and hard worker errors are never resumed.
5. Diffs the worktree against the snapshot, checks for forbidden paths, checks
   that `share/` was not changed during the run, compares the worker's
   `files_changed` with the diff, then runs the `Acceptance:` command once, in
   the worktree.
6. Appends a row to `.handoff/usage.csv` and prints a compact report ending in
   `HANDOFF: OK` or `HANDOFF: FAILED <code> <reason>`.

It never commits, merges or pushes unless `--commit` is passed. The user does
that after reviewing.

## Worktrees

Each handoff branch lives in its own checkout:

```text
your tree            .handoff/worktrees/handoff_change-hello/
  master (untouched)   handoff/change-hello
  your uncommitted     the worker's edits, uncommitted
  work                 acceptance log, report, last-run.json
```

Because of that:

- your branch, index and uncommitted work are never touched — the worker starts
  from the commit, not from your scratch edits;
- two handoffs in one repo no longer collide, and `--continue-rounds` stays
  inside the same directory;
- a revision (same `--branch`, or `--conversation`) reuses that worktree, so it
  still sees the previous round's uncommitted changes.

Review and finish in the worktree:

```bash
git -C .handoff/worktrees/handoff_change-hello diff
git -C .handoff/worktrees/handoff_change-hello add -A
git -C .handoff/worktrees/handoff_change-hello commit -m "restyle conflict screen"
git merge handoff/change-hello
```

Or pass `--commit` and the harness commits for you on the handoff branch after a
passing acceptance, leaving only `git merge handoff/<slug>`. Without
`--commit`, the report's `next:` line prints the exact commands.

Worktrees pile up, one per brief. `handoff prune` removes the ones whose work is
committed and keeps the ones with uncommitted changes (it refuses to throw work
away unless you pass `--force`); the branches themselves are always kept.

A branch created before worktree isolation has no worktree and cannot be
reopened in place — the harness says so and prints the `git worktree add` command
instead of silently reusing it.

## Workers

`--worker` names a file in `share/workers/`, not a hardcoded CLI. Each adapter
wraps one CLI and the harness knows nothing else about it:

| Adapter | CLI | Resumes with | Effort flag |
| --- | --- | --- | --- |
| `agy` | Gemini Hydrogen | `--conversation` | `--effort` |
| `vibe` | Mistral Vibe | `--resume` | `--thinking` |
| `copilot` | GitHub Copilot | `--resume` | none |
| `opencode` | OpenCode | `--session` | none (model variant) |
| `codex` | OpenAI Codex CLI | `resume` subcommand | `-c model_reasoning_effort` |
| `claude` | Claude Code | `--resume` | `--effort` |

An adapter sets a little metadata (`adapter_provider`, `adapter_resume_flag`,
`adapter_effort_flag`, `adapter_raw`) and three functions — `adapter_validate`,
`adapter_args`, `adapter_parse` — plus an optional `adapter_cap`. Adding a
provider means adding a file; `handoff init` then scaffolds it in new repos and
`handoff doctor` lists it. The full contract is in
[`share/workers/README.md`](share/workers/README.md).

`opencode` was verified end to end: `opencode run --help` (v2.4.3) for the flags,
then a real headless run through the harness for the `--format json` event
stream. `codex` and `claude` have flags verified from `codex exec --help`
(0.172.0) and `claude --help` (2.1.332) with output parsed defensively;
`copilot` is documented flags only, not yet run here.

**Providers are not workers.** OpenRouter, xAI, Meta/Llama and any router have no
agent loop of their own, so there is nothing to wrap. Either set
`--model provider/model` on an adapter that already exists, or copy a preset from
`share/workers/templates/` — `openrouter.sh`, `grok.sh` and `meta.sh` are thin
aliases over the verified `opencode` adapter, so they cannot rot on their own
parser. A new *CLI* is a copy of `templates/_template.sh`: the checklist, the
canonical result shape and the provider matrix are in
[`share/workers/templates/README.md`](share/workers/templates/README.md).
Templates start with `adapter_ready=0` and refuse to run, and `handoff doctor`
reports one as a warning, so an unfinished adapter cannot pass for a working one.

A repo can ship its own adapter at `.handoff/workers/<name>.sh`, but it is only
read with `HANDOFF_ALLOW_REPO_WORKERS=1`: sourcing one runs that repository's
shell with your permissions.

### Vibe: a slimmer session (recommended)

Every step a worker takes re-sends Vibe's own system prompt and the
definitions of all 25 of its tools before any of the task, so that fixed part
is paid again on every step. A handoff only needs to read, write, edit and run
a command, so one setting trims the rest:

```bash
handoff config set workers.vibe.slim true          # this repo
handoff config --user set workers.vibe.slim true   # every repo on this machine
```

On a new session this passes `--enabled-tools read_file write_file edit bash`
(Vibe searches through `bash`; it has no `grep` tool) and
`--system-prompt-file share/workers/vibe-system.md`, a four-line prompt in place
of Vibe's own. A resumed round keeps what the session started with. Your own
Vibe sessions are unaffected: nothing is written to `~/.vibe`.

Measured on 2026-12-03 (deepseek-v4-1-flash-1017, one call, empty repo):

| session | input tokens per call |
| --- | --- |
| Vibe's defaults | 8,709 |
| four tools | 7,842 (−10%) |
| four tools + the short prompt (`slim`) | 6,085 (**−30%**) |

In real handoffs the gap is larger than the per-call figure, because the
short prompt also keeps the worker from re-reading its own edits and running
extra commands. Two runs of similar size, both with briefs written to the
`handoff-brief` skill: 17 steps and 333K tokens without slim, **8 steps and
98K tokens with it**, both passing first try. **Turn it on for every repo that
uses vibe** (`--user`); it stays opt-in only so that an upgrade never changes
how your runs behave without you choosing it.

A 17-step run spends about 45K fewer tokens on the fixed part alone. What is
left is Vibe's built-in plugin catalogue and tool guides, which no flag turns
off. The trade-off: Vibe's own prompt teaches it its tools and conventions, so
watch the first few slim runs' `steps` in `.handoff/usage.csv`. If they rise,
turn it off again with `set workers.vibe.slim false`.

A second, separate brake: `handoff config set workers.vibe.max_tokens 500000`
passes Vibe's `--max-tokens` on every round, so a run that goes wrong stops at a
token budget instead of running to the turn cap. It saves nothing on a run that
goes right; it bounds the one that does not.

### Codex and Copilot: the same trim

`workers.codex.slim` and `workers.copilot.slim` do the same job for those CLIs,
on a new session only:

- codex: `--disable` for the browser, computer-use, image, sub-agent, app,
  plugin, goal and search features; `web_search="disabled"`;
  `project_doc_max_bytes=0` (no AGENTS.md); and the short worker prompt in
  `share/workers/vibe-system.md` as `model_instructions_file`.
- copilot: `--excluded-tools` for web, sub-agents, workflows, SQL, docs and
  semantic search; `--disable-builtin-mcps`; `--no-custom-instructions`.

Measured on `bugfix/fix-the-off-by-one`, two runs each, all passing
(2026-12-04): codex fell from ~58.8K to ~24.7K tokens a run (-58%), and its
fixed cost per request from 13.4K to 6.0K input tokens; copilot fell from
63-81K to 31-39K input tokens for the same 4-5 steps (-51%). Copilot's quota
counts premium requests, not tokens, so there the gain is speed, not allowance.

```bash
handoff config --user set workers.codex.slim true
handoff config --user set workers.copilot.slim true
```

## Report

```bash
handoff-report
handoff-report --since 2026-12-01
handoff-report --top 10
handoff-report --fails
```

`handoff-report` reads `.handoff/usage.csv` and groups runs by worker and
model: runs, pass rate, median total tokens, cache reads, median duration and
cost. It also lists the heaviest runs (default 5, `--top N`) and the five most
recent failures, and prints `requested` versus `used` whenever the CLI resolved
the model to something else.

Cost comes from the worker, so it is only there when the provider reports it:
rows written before the column existed print `-`, a free model prints `$0.00`,
and nothing is estimated. That is why the model, the provider and the actual cost
are recorded on every row even when the cost is zero. `--fails` prints every failed run instead of the summary. Columns are
looked up by header name, so rows written before `cache_read_tokens`, `steps`
or `rounds` existed still count.

Every run ends with one machine-readable verdict line:

```text
HANDOFF: OK
HANDOFF: FAILED 1 acceptance
```

`--json` replaces the prose with one object: `verdict`, `exit_code`, `reason`,
`branch`, `worktree`, `commit`, `worker`, `model`, `acceptance`, `changed`
(paths), `files_changed` (count), `tokens`, `duration_s`, `steps`, `cost_usd`,
`rounds`, `warnings`, `summary` and `conversation`. Setup failures print a smaller object with
`verdict`, `exit_code` and `reason`; the diagnostic stays on stderr.

## Benchmark

Which worker should get this kind of task? `handoff benchmark` answers it by
running one brief across several workers and models, then putting the results
side by side:

```bash
handoff benchmark .handoff/task.md --workers agy,vibe --models a,b
handoff benchmark .handoff/task.md --workers agy,vibe --repeat 3
handoff benchmark .handoff/task.md --workers agy --dry-run   # the plan, nothing spent
handoff benchmark list                                       # every sweep, newest first
handoff benchmark show                                       # the newest one
handoff benchmark show <id> --json                           # one id, or a prefix
```

Every combination is an ordinary run: its own branch and worktree, the same
guards and acceptance command, its own row in `usage.csv`. The engine adds
bookkeeping only — `.handoff/benchmarks/<id>/manifest.json` plus one stored run
object per sample — and one table:

```text
benchmark 20261203T052802Z-restyle-conflict-screen
  brief:   .handoff/task.md
  base:    6d6de49...   repeat: 1   workers: agy, vibe, claude
  ran:     5/5 samples, 5 passed, 0 acceptance failed, 0 error(s)

  worker   model           n   pass   median   tokens      cost  saved  ledger
  agy      gemini-3-pro    1    1/1      41s    18204       n/a    n/a  agrees
  agy      gemini-3-flash  1    1/1      19s     9110       n/a    n/a  agrees
  claude   sonnet-4-5      1    1/1      38s    22871     $0.61   base  agrees
  vibe     mistral-medium  1    1/1      22s    11002     $0.04 +$0.57  agrees
  vibe     mistral-small   1    1/1      17s     7830     $0.01 +$0.60  agrees
```

Include `claude` in `--workers` and the table answers the other question —
*what would this have cost me if I had not delegated it?* — as a `saved` column:
claude's own reported cost for the same brief, minus this row's. `base` marks the
row the others are measured against.

Four rules, and they are why this lives in the core rather than in a script
beside it:

- **Cost is `n/a` unless the worker reported one.** The core writes `0` into its
  own JSON either way, so the adapter's file is what decides: a free model prints
  `$0.00`, an unreported cost prints `n/a`, and neither is estimated.
- **Every sample is cross-checked against `usage.csv`.** The stored object is a
  claim and the run log is the record, so a row that disagrees prints `DIFFERS`
  and a warning instead of a quiet pass.
- **`--repeat N` reports medians, not one lucky run.** Pass rate, median time and
  median tokens are computed per worker:model; a sample that never ran is marked
  `*` and counted as unfinished, never as a failure.
- **A saving is measured, never tabled, and only where the work compares.** The
  baseline is claude's reported cost in the same sweep — there is no price list
  in this project, so a worker that reported no cost has no saving, and neither
  does a sweep without claude. And a worker that is merely cheaper *because it
  failed* gets `n/a`: a figure is claimed only where both sides reported a cost
  and both passed every sample they finished, with the reason printed when they
  did not (`n/a because: quality differs: 1/1 passed here, 0/1 with claude`).

A sweep exits `0` when every sample passed, otherwise with the worst code a run
can return (`1` acceptance, `2` worker, `4` forbidden). Nothing is spent until
the first combination's own plan resolves, so a brief with no `Acceptance:` line
or a worker name with no adapter costs a few hundred milliseconds and no quota.
Samples run one at a time on purpose: a benchmark that competes with itself
measures contention, not the worker.

A sweep leaves one worktree per sample, so the diffs stay reviewable with
`git -C .handoff/worktrees/<branch> diff`. `handoff prune` keeps a worktree that
still holds uncommitted work; branches are never deleted for you.

The same table is the management interface's fifth tab (`handoff-tui`, which
reads `handoff benchmark show --json` rather than recomputing anything), `saved`
column included.

### The briefs that ship with handoff

`test/benchmarks/` holds one directory per fixture — a repo, a `brief.md`, a
`check.sh` and the `solution.patch` that satisfies it — so there is something to
compare workers on before you have written a brief of your own:

```bash
handoff briefs                     # everything this install can run, two kinds
handoff briefs --json              # the same list as one object
handoff benchmark suites           # the fixtures, by category and difficulty
handoff benchmark try data/csv-to-json --workers agy       # one sample of one fixture
handoff benchmark validate data/csv-to-json                # is its check honest?
handoff benchmark validate all                             # every fixture
```

`handoff briefs` is one list of two kinds, and the difference matters: a
**benchmark** brings its own repo and a check that decides pass or fail from the
code alone, so two workers are comparable; a **tool** brief answers with findings
instead of code — today `handoff review <branch>`, which needs a branch with a
diff. The CLI and the management interface read the same call, so a fixture added
to `test/benchmarks/` appears in both.

`benchmark validate` is the check that keeps the fixtures honest, and it asks no
worker: it copies the fixture's repo to a temp directory, runs `check.sh` (which
must **fail** — a fixture whose check already passes proves nothing), applies
`solution.patch` and runs `check.sh` again (which must **pass**). It prints one
line per fixture and exits 1 if any of them is broken, 3 if nothing matched the
name. `--json` is `{checked, passed, benchmarks: [{id, ok, reason, log}]}`.

The Run tab's `benchmarks` and `tools` sections are that same list: `enter` on
a fixture shows its plan and spends nothing until you answer `y`, `v` runs
`benchmark validate` on it, and the review tool asks for its branch's dry run
first.

What that is not yet: an estimate for a worker that reports nothing. Comparing
agy against claude needs a price for the model, and `handoff prices` (below) is
where you type one. The estimate itself — what claude *would* have cost, and a
running tally in money and claude tokens — is specified in
[`docs/savingsnext.md`](docs/savingsnext.md), together with recommendations and
the marketplace. The Planned tab says the same in the app.

## Review

A review runs only when you ask for it — there is no hook, no step of
`handoff <brief>`, no default. You name a branch and handoff sends its diff to
up to three workers, each of which reads the diff and reports findings without
editing anything. A live worktree is reviewed against the run's recorded base;
a plain branch against its merge-base with HEAD. A diff over 400 lines is
refused, so you review it in pieces.

Every reviewer gets the same brief — find correctness bugs only, each with a
file, a line, a one-line claim and the evidence, and never an edit. The
acceptance command is
`git diff --quiet && test -z "$(git status --porcelain)"`, which fails any
reviewer that edits anything.

```bash
handoff review <branch> [--workers a,b,c]          # send a diff to up to 3 workers
handoff review <branch> --dry-run                  # who, and the diff size; nothing spent
handoff review show [<id>] [--json]                # the grouped findings
handoff review mark <id> <n> confirmed|false-positive [--missed-by-claude]
handoff review stats [--json]                      # precision per worker and model
```

Findings land in `.handoff/reviews/<id>/`. `show` folds findings two workers
make within 3 lines of each other in the same file into one line carrying
`[2/3]`, so agreement is visible. Every finding is a claim, so the output never
says "bug": you check each one against the code, then `mark` records your
verdict. `stats` reports each worker's precision, the tokens per confirmed
finding, and which confirmed findings Claude's own review missed — the number
that decides whether reviewing through workers is worth the spend. Nothing here
writes config.

In the TUI, the History view lists the runs you have already made: select one and
`v` shows the branch, the diff size, the reviewers and the estimated cost; `y`
sends it.

## Prices, and the money you read them in

A price is the one number a vendor will not let you derive, and nothing here
fetches or ships one: `handoff prices` shows what *you* typed, when you typed it,
and refuses to invent the rest.

```bash
handoff config --user set prices.claude-sonnet-4-5.in 3        # USD per Mtok
handoff config --user set prices.claude-sonnet-4-5.out 15
handoff config --user set prices.claude-sonnet-4-5.cache_read 0.3

handoff prices                                  # the table, with each row's age
handoff prices --model claude-sonnet-4-5 --tokens 40000,3000
```

```text
handoff prices

  model                             in/Mtok   out/Mtok  cache/Mtok  as of       age
  claude-sonnet-4-5                 CA$4.11   CA$20.55     CA$0.41  2026-12-03  today
  fake-model-1                   not priced          -           -  -           -

  USD per million tokens, typed by you: no vendor price is fetched or
  shipped, and every row carries the day it was typed.
  amounts in CAD at 1.37000 per USD (rate typed 2026-12-03)
```

Three details carry the honesty of it:

- **`not priced` is a row worth seeing.** The table lists every model a
  configured worker asks for, priced or not. That row is the one to fill in.
- **The date is part of the price.** A row older than 90 days is flagged, and
  `--stale-days N` moves the line. Prices move; a bare number would not say so.
  A *price* is never fetched — only the display rate is, and the table says which
  of the two a number is.
- **Your currency is a presentation, not a fact.** Vendors publish USD, so that
  is what is stored. The code is yours; the rate is the one number that can be
  checked against a published source, so it is read from the European Central
  Bank's daily reference table (no key, no account), cached for a day, and
  stamped with the day it was published. A rate you typed yourself wins, and is
  marked `typed` rather than `ecb`. With a code but no rate, the amounts stay in
  USD — with the `$` still on them — and the table says why. `handoff currency`
  shows the rate (and `--refresh` asks again); `--usd` ignores the conversion for
  one look. `handoff init` offers the fetched rate in step 5, so pressing enter
  takes it.

`--tokens IN,OUT` prices one token count on one model, in and out and cache read
separately, and prints the price it used and the day it was typed. That is the
primitive the estimate and the tally will call, so there is one implementation of
"what did these tokens cost" rather than four.

## Quota

`/usage` in a worker CLI tells you what is left. `handoff quota` asks the same
question of every configured worker, in one table, without spending tokens:

```bash
handoff quota                      # bar, percentage left, reset countdown
handoff quota --json               # one object for scripts and the TUI
handoff quota --live               # ask the provider (the default)
handoff quota --local              # read only what is already on disk
handoff quota --cached             # answer from the cache, probe nothing
handoff quota --refresh            # ignore a cached reading
handoff quota --worker claude      # one worker
```

```text
WORKER   PROVIDER   ALLOWANCE                                  RESET             PACE             READING
claude   anthropic  #################### 100% left 5h          no reset time     -                just now · fresh
claude   anthropic  #-------------------    9% left weekly    resets in 1d15h   117% over        just now · fresh
codex    openai     ############--------   63% left 5h        resets in 12h35m  34% comfortable  just now · fresh
agy      google     -- no quota source                                            -                antigravity-usage is not installed; npm install -g …
vibe     mistral    ###################-  95% left vibe budget resets in 28d19h  -                just now · fresh · 143.12 usd left
copilot  github     #################### 100% left premium req resets in 27d3h  0% comfortable   just now · fresh

PACE is the percentage of the window you would have used when it resets,
if the average rate of that reading held to the end. Linear, measured from
the reading itself: a projection, not a forecast.
```

Three rules make the numbers trustworthy:

1. **A reading comes from a source that published it.** Each adapter either reads
   a file its CLI already wrote, or (with `--live`) asks the provider with the
   CLI's own credential. A worker that publishes nothing shows
   `no quota source` and a reason. There is no estimate, no interpolation and no
   zero standing in for "unknown".
   A probe may run a helper CLI to get there (agy's numbers come from
   `antigravity-usage`), and when that helper is missing the row says which
   command would install it — handoff never installs anything for you.
2. **Every reading says how old it is.** A percentage from three hours ago is
   labelled `3h ago · stale`. The reset countdown is recomputed from its own
   timestamp on every frame, so the clock keeps moving even when the reading
   does not.
3. **The one number that is arithmetic says so.** `PACE` is where the reading
   lands if its own rate holds: `used% × window ÷ elapsed`, with the elapsed time
   measured at the moment the reading was taken, not at "now" — a percentage from
   05:00 paired with the elapsed time at 09:00 would credit five hours of spend
   to two. It is a straight line through one reading, so it is a projection and
   never a forecast, and it prints `-` rather than a number when the arithmetic
   would be dishonest: no percentage, a window with no length (a prepaid
   balance), no reset time, a window that has rolled over, a reading older than
   its own window, or a reading from the first 5% of a window, where one burst
   is not yet a rate. The reason is in `--json` (`pace.reason`) and in the TUI's
   worker panel.

`PACE` bands, which are also the TUI's colours: under 85% **comfortable**
(green), 85–95% **tight**, 95–105% **on-time**, 105–125% **over**, above that
**well-over** (red). A row is coloured by its pace when there is one, because
"80% left" means two different things three quarters into a fixed window and two
hours into a weekly one. The TUI asks the terminal for 256 colours for this: it
draws green-yellow, yellow, orange and red there, and folds the five bands onto
green/yellow/red where only eight colours exist.

| worker | source | windows |
| --- | --- | --- |
| `codex` | its own rollout JSONL (`token_count` → `rate_limits`) | 5-hour + weekly, exact, offline |
| `claude` | OAuth `api.oauth/usage` under `--live`; otherwise the last `rate_limit_info` in its newest session files | 5-hour, weekly, monthly credits (when enabled) |
| `opencode` | OpenRouter's `api/v1/credits`, when its key is in opencode's auth store | prepaid credits, dollars, no reset |
| `agy` | `antigravity-usage quota --json`, once that helper is installed and logged in | plan credits and the tightest model, with resets — the helper's `n/a` is read as no usage remaining, so that model reads 0% left |
| `vibe` | `api.mistral.ai/v1/billing/budget` with the key Vibe already uses (`MISTRAL_API_KEY`, else `~/.vibe/.env`) | the plan's monthly budget in dollars, its reset, and a separate window for pay-as-you-go once that is spent |
| `copilot` | `api.github.com/copilot_internal/user` under `--live` (undocumented), with `COPILOT_GITHUB_TOKEN`, `GH_TOKEN`, `GITHUB_TOKEN` or the `gh` login | premium requests per month (and chat or completions when the plan meters them), with the reset date |

`agy` keeps its allowance to itself — it refreshes it over gRPC for its own
`/usage` screen and writes nothing to disk — so its numbers come from an optional
third-party CLI, which reads the same account from the IDE's local server or the
Cloud Code API:

```bash
npm install -g antigravity-usage      # the only optional dependency
antigravity-usage login               # once, unless Antigravity is running in your IDE
antigravity-usage quota --json        # what handoff reads
```

Handoff never runs `npm install` for you: without the helper the row says
`antigravity-usage is not installed; npm install -g antigravity-usage`, and once
it is installed but not logged in it repeats the helper's own sentence. Its
percentages are fractions (`0.246` = 24.6%), which is why the bar reads 24.6% used
of 5000 plan credits rather than 0.2%.

**These settings are per machine, not per repo** — an allowance belongs to the
worker's account, so the same claude subscription is the same 9% left in every
project. They live in one file, `~/.config/handoff/config.json` (or
`$XDG_CONFIG_HOME`), which needs no repository:

```bash
handoff config --user                        # show it
handoff config --user set quota.mode live     # the default
handoff config --user set quota.mode local    # never read a credential
handoff config --user set quota.ttl 120       # reuse a reading for two minutes
```

The same file holds every fact that is about the machine rather than the project,
and a repo's `.handoff.json` overrides any of them key by key:

| machine file (`config --user`) | repo file (`.handoff.json`) |
| --- | --- |
| `default_worker`, `workers.*` (command, default, models, effort, max_turns, max_price, enabled) | `forbidden`, `refuse_if_exists`, `allow_refuse_env` |
| `timeouts.*`, `continue.*`, `warnings.*`, `preflight.*` | `branch_prefix`, `worker_card` |
| `quota.*`, `credits.*` | `quota.*` and `workers.*` as deliberate overrides |

Only those keys may travel from the machine file: a stray `forbidden` there could
never silently protect every repository.

- `mode` — `live` (default) lets `adapter_quota_probe` ask the provider with the
  CLI's own stored credential: the token is read in-process, never printed and
  never written anywhere by handoff, and a failed probe is reported as a failure.
  `local` reads only what is already on disk, so no credential and no request.
  `handoff quota --local` / `--live` override it for one call, and
  `HANDOFF_QUOTA_MODE` / `HANDOFF_QUOTA_TTL` override it for one shell.
- `ttl` — how long a reading is reused before the next ask. A repaint inside the
  ttl costs nothing, so the TUI cannot become a request per second. Readings with
  no numbers (a gap, or a failed probe) expire after 15s so they cannot pin
  "no source" for a whole minute.
- The cache is one file for the machine (`~/.cache/handoff/quota.json`), because
  a second repo must not pay for a second probe.
- `status` and `doctor` read that cache and never spend a request (`quota
  --cached`): they are drawing a screen, not collecting data. One provider call
  can cost most of a second, and a repaint must not wait for it. `handoff quota`
  still probes, and the TUI refreshes the numbers on its own 30s timer.

Measured on a laptop, before and after that split: `handoff status` 2.4s → 0.2s,
`handoff doctor` 1.2s → 0.1s, and a keystroke in the TUI never blocks on a
subprocess at all.

### Credits: when a subscription has no meter

`/usage` inside a CLI tells you about a subscription because the CLI asks the
provider. Some plans publish that meter (`vibe` through Mistral's billing
endpoint, `opencode` through OpenRouter's credits, `claude` through its usage
endpoint) and there is nothing to configure. For a plan whose meter is not
published anywhere — an included monthly credit, a seat with no API at all —
handoff cannot invent the number. It can do three things instead, in order of
trust:

1. **Ask, when an adapter can.** Nothing to configure, and it beats a typed
   figure whenever both exist.
2. **Take the figure you enter**, stamped with the day you entered it — the
   copilot seat, an included monthly credit, anything the provider keeps to
   itself:
   ```bash
   handoff config --user set credits.mistral.monthly_usd 150   # the allowance
   handoff config --user set credits.mistral.used_usd 7        # where you are now
   handoff config --user set credits.mistral.reset_day 1       # cycle start
   handoff config --user set credits.mistral.note "student plan"
   ```
   The `used_usd` write stamps `used_at` automatically, and the row says *you
   entered this on 2026-12-03* rather than pretending it is live.
3. **Sum what handoff itself spent**, from a machine ledger every run appends to
   (`$XDG_STATE_HOME/handoff/spend.csv`, default `~/.local/state/handoff/`). That
   is a floor, not a meter, and the row says `handoff runs only`.

```text
worker    left                  %   window        resets in    reading
vibe      ███████████████████░  95%  vibe budget   28d 19h      just now · $143.12 left · $6.88 of $150.00
copilot   --------------------  n/a  -             -            1h ago · you entered this on 2026-12-03
```

A provider that does answer beats a figure you typed, and the row says which it
was: `mistral billing api` when the endpoint answered, *you entered this on …*
when it could not, `handoff runs only` when it is the ledger's floor.

`credits.<key>` is keyed by worker name *or* provider name (`vibe` or `mistral`),
so one account behind two CLIs is counted once; a worker key wins when both
exist. With no `monthly_usd` there is no bar, only what has been spent. The
whole block is machine-level, so `handoff config set credits...` in a repo is
refused — an allowance is a fact about your account, not about a project.

`handoff init` asks for it: which allowance each worker's plan carries, what has
been spent, and the reset day. That step is also where the optional
`antigravity-usage` helper gets offered, since it is the one quota source that
needs a second install. By hand it is the same command:

```bash
handoff config --user set credits.vibe.monthly_usd 25
handoff config --user set credits.vibe.used_usd 7      # stamped with today
handoff config --user set credits.vibe.reset_day 1
```

A repo may still override either key in its own `.handoff.json` — useful for a
shared checkout that must never probe — but that is the exception, not where the
setting belongs:

```json
{ "quota": { "mode": "local" } }
```

The same object is inside `handoff status --json` as `quota`, and the TUI's
Overview and Workers panel draw it: `mode`, `ttl`, and per worker `name`,
`available`, `source`, `observed_at`, `age_s`, `stale`, `reason` and `windows[]`
with `kind` (`rolling` | `monthly` | `prepaid`), `label`, `window_s`,
`used_percentage`, `remaining_percentage`, `resets_at`, `resets_in_s`, `limit`,
`used`, `remaining` and `unit`. Fields are appended, never renamed.

## Exit codes

| Code | Meaning |
| --- | --- |
| 0 | ok |
| 1 | acceptance failed |
| 2 | worker failed or did not report `done` |
| 3 | brief, config or setup problem |
| 4 | a forbidden path was touched; undo it, never accept it |

A benchmark sweep returns the worst code among its samples, so `0` means every
combination passed (see [Benchmark](#benchmark)).

## Safety model

This is a workflow gate, not a sandbox. Workers run with their non-interactive
permission flags on a branch, with a clean tree and protected paths refused.
The harness hashes `share/` before and after each run, so a worker that edits
the worker card, hooks or schema is caught. A worktree isolates the checkout,
not the disk: a worker can still write outside it through an absolute path. The git hooks are a speed bump, not
a security boundary: a determined worker could unset them. Use a container or
VM if the code is untrusted, and never put real user data in a repo that is
handed to an outside model.

## Layout

```text
.claude-plugin/plugin.json       plugin manifest
.claude-plugin/marketplace.json  single-plugin catalog
bin/handoff                      entry point: resolves paths, sources lib/handoff/, runs main
bin/handoff-report               usage summary (also handoff report)
bin/handoff-tui                  entry point: puts lib/tui on the path, hands over to tui.cli
bin/handoff-session-hint         SessionStart hook: plan and delegate (session.hint)
hooks/hooks.json                 registers that hook for the plugin
lib/handoff/<command>.sh         the core, one file per command (sourced, never executed)
lib/handoff/run.sh               one run: guards, worktree, rounds, verdict, report
lib/tui/<concern>.py             the interface: style, fmt, core, quota, run, bench, views, screen, cli
commands/handoff.md              /handoff:handoff workflow
skills/handoff-brief/            skill: how to write a brief and run a worker cheaply
skills/handoff-tests/            skill: how to lay out tests so workers stay cheap
share/worker-card.md             instructions prepended to every brief
share/workers/<name>.sh          one adapter per worker CLI
share/workers/templates/         skeleton + provider presets for new workers
share/report.schema.json         worker report shape
share/hooks/                     git hooks that refuse commit and push
examples/.handoff.json           starting config for a new repo
examples/task.md                 annotated brief template
docs/TUI-DESIGN.md               design doc + what is built
test/                            fake-worker tests
install.sh                       shell install (binaries, /handoff, the two skills)
LICENSE                          MIT
```

## Tests

```bash
test/run.sh                              # every file in test/cases/, in order
test/run.sh test/cases/070-prices.sh     # one file, on its own
```

`test/lib.sh` holds the setup and shared fixtures; each feature has its own file
in `test/cases/`, and every file passes run on its own as well as in the full
suite. A new feature gets a new file, so a brief's `Acceptance:` runs that file
and a worker reads ~100 lines instead of the whole suite (the `handoff-tests`
skill, `skills/handoff-tests/SKILL.md`; `share/tests.md` links to it).

The tests use fake `agy` and `vibe` binaries on `PATH`; they do not call a real
model. They cover success, acceptance failure, forbidden scope, forbidden
writes, no-op runs, worker failure, report-vs-diff warnings,
`refuse_if_exists`, missing `Requires:` commands, preflight lint, `--json`
(including early failures), `--dry-run`, shared-harness tampering, auto-continue
(the round cap, hard errors, a missing conversation id, and vibe's resume), the
`handoff-report` summary, `doctor`/`init`, and worktree isolation (the user's
tree untouched, revision reuse, `--commit`, two runs in parallel, a legacy
branch, and `prune`), the cost columns and requested-vs-used reporting, and the
adapter contract (including an OpenCode event stream parsed without the CLI),
templates that refuse to run until finished, a provider preset delegating to
opencode, codex dropping `--json` on a resumed round, the benchmark engine (a
dry run that spends nothing, one branch/worktree/stored object/usage row per
combination, cost as `n/a` when the worker reports none, a result that disagrees
with `usage.csv` marked `DIFFERS`, an unfinished sample marked rather than
failed, the sweep's exit code, and `list`/`show`), the `status` object (with
and without a config, and with usage), every TUI view rendered through `--dump`,
and that `handoff-report --json` agrees with its own prose table, and quota:
codex's own rate limits read from a fixture rollout, a gap stated rather than
zeroed, the Claude probe mapped through a fake `curl` (5-hour, weekly and monthly
credits) including the ttl cache and a 401 reported as a 401, `status` carrying
the same object, the cache falling back to the user cache dir outside a repo,
`quota.mode`/`quota.ttl` written through `config`, and the bar reaching both the
CLI table and the TUI's Overview and Workers panel.

The Models tab is covered the same way: `--dump models` must render the
core's own table (including a cost nobody reported, a ledger row that disagrees
and the `saved` column), an empty list must say what is missing, and under a pty
the `b` → brief → plan gate must spend nothing until `y`, after which the sweep's
two samples and two usage rows exist.

Savings has its own cases, run against a fake `claude`: a baseline of `$0.50`
gives a `+$0.48` saving for a `$0.02` worker and `base` on claude's own row, a
sweep without claude says so, a worker that reports no cost is `n/a`, and a
claude sample that fails acceptance while a cheaper worker passes produces no
figure at all — only the reason. That fake is also the only test that runs the
claude adapter end to end, which is how its parser was found broken.

The Run view is covered twice over: `handoff-tui --plan` must be the core's own
dry run (a plan leaves no worktree and no usage row), and under a pty the
confirmation gate is driven for real — answering `n` must spend nothing, and
answering `y` must produce a `PASS` row in `usage.csv`. The screen is not the
proof; the log is. The Workers tab is driven the same way and its result is
checked in `.handoff.json`, and the layout is pinned from both ends: a 40-column
frame must not exceed 40 columns, and `HANDOFF_ASCII=1` must produce no box
characters at all.
