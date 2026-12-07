# Handoff — session handoff

Working note for whoever picks this up (me, another agent, or future you after a
context clear). **This file is gitignored on purpose** — it is internal state, not
product documentation. The product docs are `README.md`,
`share/workers/README.md`, `share/workers/templates/README.md`, and the design
spec in `docs/TUI-DESIGN.md`.

- Written: 2026-12-03; last updated the same day, after the setup-screen session
  below (§18). Header reflects commit `ad40ef2` plus the **uncommitted** work in
  §18 — 8 files, listed there.
- Branch: `main`. **Nothing is pushed**: `origin` is `Braydenp006/handoff` and
  publishing is the user's call, not the agent's.
- Version: `1.23.1` in `.claude-plugin/plugin.json`.
- Tests: **173 pass, 0 fail** (`./test/run.sh`, ~6 min; the pty cases dominate
  once `script(1)` is used). No real model is called; no test touches the
  network, a real credential, or the user's real config/cache/ledger — the quota
  cases use a fake `curl`, the currency cases a local ECB fixture, and fake
  helper CLIs on `PATH`, with `XDG_*_HOME` redirected under a temp dir per run.

**If you only read one thing:** benchmarks are done (§12–§14): `handoff benchmark
<brief> --workers a,b` runs one brief across every combination through the
ordinary run path, tab 5 renders the result as the same matrix, and with `claude`
in the sweep each row carries a `saved` figure measured against claude's own
reported cost — never an estimate, and never claimed for work that failed. The
claude adapter's parser was found broken during that work (§14) and is fixed.

The first wizard (§16) is the **line interview**: `handoff init --wizard` (or
`W` in the screen) asks the seven steps of design §5 (machine, claude, workers and
models, defaults, allowances, protected paths, a check), writes every answer
through `handoff config` the moment it is given, and is therefore resumable (`q`
keeps what is written) and idempotent (an all-enter re-run leaves the config byte
for byte the same). It is still the only place the monthly allowance is asked
(§18), and a pipe still gets the old one-shot scaffold. The one optional install,
`antigravity-usage`, runs only after a `y`, and its own `login` stays yours.

**The setup wizard is finished** (§18): `handoff init` on a terminal, `w`, or the
first run of `handoff` open one curses screen with five stages — environment,
workers, models, execution, review — centred in the terminal, the cursor row in
reverse video, the model ids asked of each CLI in the background and typed into a
box under the instructions where a CLI will not list them. Nothing is written
until the review stage is confirmed, and the machine is only marked set up when
`handoff doctor` has no required failure. The Settings view is gone: its
read-only facts are stage 1 and the values it let you read are stage 4, next to a
line saying what each one does.

The newest thing before that (§17) is the **typed price table and the currency**: `handoff
prices` shows what each model costs per million tokens, when you typed that
number, and lists every unpriced model a configured worker asks for; a display
currency (`CAD`, `EUR`, …) is typed and stamped the same way, and with no rate
typed the amounts stay in USD rather than being converted 1:1.

What is left is the **estimate and the tally** the table enables — what claude
would have cost, and the running total in money and claude tokens — then
recommendations and the marketplace. All of it is specified in
`docs/savingsnext.md` (§8).

---

## 1. What this is

`handoff` hands one scoped, mechanical coding task to a cheaper worker CLI. Claude
(or a human) writes a brief; the harness gives the run its own git worktree,
runs the worker headless there, guards forbidden paths, runs the acceptance
command itself, and prints a verdict plus a row in `.handoff/usage.csv`. It
never commits unless asked (`--commit`), never merges, never pushes.

One run, end to end:

```bash
handoff .handoff/task.md          # brief → worktree → worker → diff → acceptance → report
handoff status --json             # everything the TUI renders
handoff quota [--live]            # bar, % used, reset countdown, per worker
handoff config                    # read or edit .handoff.json (the only writer)
handoff-report                    # pass rate, median tokens, cost, heaviest runs
handoff benchmark task.md --workers agy,vibe --models a,b
                                  # one brief across workers/models, one table
```

## 2. The one rule that matters

**One core, three interfaces.** `bin/handoff` (bash) *is* the core: orchestration,
workers, git isolation, config, usage. The Claude plugin, the CLI, and the TUI
are interfaces over it. The TUI reads `handoff status --json` and shells out for
every action; it holds no logic of its own. Do not reimplement core behaviour in
an interface — that is how the numbers start disagreeing, and it is a hard
requirement in the design doc (§10.2).

This is now enforced in three places, and all three were deliberate:

| the TUI needs | it calls | it never does |
| --- | --- | --- |
| facts to render | `handoff status --json` | read git, cost or `usage.csv` itself |
| quota to render | `handoff quota --json` (also inside `status`) | read a CLI's files or call a provider itself |
| a run's plan | `handoff <brief> --dry-run --json` | compose a plan or add a flag |
| a config change | `handoff config <action>` | edit `.handoff.json` in python |

The corollary: `bin/handoff` is callable from three directions, so keep its JSON
surfaces (`status`, `report`, `doctor`, `--dry-run`, `--json` on a run) stable
and additive. Append fields; never rename one without updating the TUI and tests.

## 3. Verify before claiming anything

```bash
./test/run.sh                       # 125 tests, fake CLIs and a fake curl on PATH
./bin/handoff doctor                # repo health; exits 1 on a required failure
./bin/handoff --dry-run brief.md    # resolved plan, spends nothing
./bin/handoff benchmark b.md --workers agy,vibe --dry-run   # the sweep's plan
./bin/handoff benchmark list        # stored sweeps, newest first
./bin/handoff tui --dump overview   # one TUI frame, no terminal needed
./bin/handoff quota --json | jq '.workers[].windows[] | {label, pace}'  # the projection
./bin/handoff-tui --dump workers --width 40      # the narrow layout
HANDOFF_ASCII=1 ./bin/handoff-tui --dump overview  # the no-box fallback
./bin/handoff-tui --plan <brief>                 # the plan Run would confirm
script -qec "./bin/handoff-tui" /dev/null        # the real curses path (needs a pty)
```

Rules learned the hard way: `--dump` never touches curses, so a pty run is the
only way to catch curses bugs; a green suite is not proof a CLI flag exists (see
§7); and never trust a worker's own summary — the diff and the acceptance
command are the truth.

`./bin/handoff doctor` **fails in this repo** with `config missing` — the handoff
repo itself has no `.handoff.json`. That is expected, not a regression.

## 4. Map

| Path | What it is |
| --- | --- |
| `bin/handoff` | 79 lines: resolves the paths, sources `lib/handoff/`, and calls `main`. Subcommands: `status`, `report`, `doctor`, `init`, `prune`, `config`, `benchmark`, `tui` — and a run is positional (`handoff <brief>`), there is no `run` subcommand |
| `lib/handoff/*.sh` | the core, one file per command: `cli` (usage, option parsing, the subcommand table, what runs first), `common`, `config`, `adapters`, `doctor`, `init`, `quota`, `credits`, `status`, `benchmark`, `prune`, `run` |
| `lib/handoff/run.sh` | one run as one function per stage: `resolve_worker`, `load_adapter`, `resolve_settings`, `validate_flags`, `guard_repo`, `preflight`, `prepare_branch`, `dry_run_plan`, `prepare_worktree`, `load_prompt`, `run_rounds`, `assess_run`, `record_commit`, `write_report` — and `run_flow` as the call list |
| `bin/handoff-report` | usage log → table or `--json` (one aggregation, two renderings) |
| `bin/handoff-tui` | 29 lines: puts `lib/` on the path, records the entry dir, hands over to `tui.cli` |
| `lib/tui/*.py` | the interface, one module per concern: `style`, `fmt`, `core` (the only door to `handoff`), `quota`, `run`, `bench`, `views`, `screen` (the `Screen` class: one method per job), `cli`, `paths` |
| `share/workers/*.sh` | one adapter per CLI: `agy`, `vibe`, `copilot`, `opencode`, `codex`, `claude` |
| `share/workers/templates/` | `_template.sh` skeleton + provider presets (`openrouter`, `grok`, `meta`) + unfinished `commandcode` |
| `share/worker-card.md` | page prepended to every brief (the anti-pattern rules) |
| `share/report.schema.json` | the report shape workers are asked for |
| `share/hooks/` | git hooks that make commit/push fail for the worker |
| `commands/handoff.md` | the `/handoff` slash command workflow |
| `test/run.sh` | the runner: sources `test/lib.sh`, then every `test/cases/NNN-*.sh` (or the files given); each file passes alone; fake workers in `test/fake-bin/`. How to add tests cheaply: the `handoff-tests` skill; how to brief: `handoff-brief` (both in `skills/`) |
| `docs/TUI-DESIGN.md` | the TUI/core design spec, with a status table |
| `.handoff/` | per-repo, gitignored: briefs, `usage.csv`, `runs/<branch>/`, `worktrees/<branch>`, `benchmarks/<id>/{manifest.json,runs/<n>.json}` |

## 5. What is built

The original nine ideas, all done: auto-continue on a cap (`--continue-rounds`,
`--continue-budget`), brief preflight (`Requires:`, lint, forbidden scope),
report-vs-diff cross-check, verdict line + `--json`, `handoff-report` (pass rate,
median tokens, cache, cost, heaviest runs, failures), config-driven defaults,
worker-card anti-patterns, `doctor`/`init`, worktree isolation.

Then the design doc's priorities 1–3, most of 5, and the surfaces 6–7 will need:

| Design item | State |
| --- | --- |
| §3 shared core | `bin/handoff`; TUI and plugin both go through it |
| §7 `handoff status` / `report` | built, JSON, tested |
| §4 Overview | built as one dashboard: system + workers-with-usage + per-model usage + recent runs |
| §4 Workers (management, priority 3) | built: list + detail panel; `d`/`e`/`m`/`a`/`x` call `handoff config` |
| §4 Usage / History | usage merged into Overview (no tab of its own); History read-only. **No Settings tab** (§18): its facts are stage 1 and stage 4 of the setup screen |
| §4 layout and theme | width-aware columns, terminal-palette colour, `NO_COLOR`, `HANDOFF_ASCII`, `--dump --width N` |
| §4/§7 Run (the only view that spends) | built: brief → core's `--dry-run` plan → `y` → streamed `handoff <brief>` |
| §7 `handoff config` | built: the only writer of `.handoff.json` — `set`, `add-worker`, `remove-worker`, `enable`, `disable`, plus `enabled: false` that a run refuses |
| §4 Quotas | **built**: `handoff quota` + adapter hooks; Overview and Workers render it |
| §4 Quota pace (burn rate) | **built** in the core: `QUOTA_DERIVE` adds `pace` per window (projected used%, band, or the reason there is none); `handoff quota` prints it as a `PACE` column, the TUI as a column + legend + detail line, coloured by band |
| §6 Benchmark engine (priority 6) | **built**: `handoff benchmark`, `list`, `show` — one ordinary run per combination, `.handoff/benchmarks/<id>/`, one aggregation |
| §4 Benchmark view (priority 7) | **built**: tab 5, `handoff benchmark list\|show --json`, plus `b` → brief → the core's plan → `y` |
| §4 Savings, measured half | **built**: the `saved` column — claude's reported cost for the same brief minus this row, only where both reported one and both passed |
| §4 Price table + currency | **built**: `handoff prices` — typed USD/Mtok per model, stamped `as_of`, listed beside every unpriced model a worker asks for; `currency.code`/`per_usd` typed and stamped, USD stored, no rate fetched |
| §4 Savings estimate, tally | not built, **specified** in `docs/savingsnext.md` §1–§2 |
| §4 Marketplace, recommendations | not built (listed in the TUI's Planned view); both are product decisions — `docs/savingsnext.md` §3 |
| §5 init wizard (priority 4) | **built, twice**: the line interview (`handoff init --wizard`, `W`) for a pipe and for anyone who prefers typing, and the **setup screen** (`w`, the first run of `handoff`, `handoff-tui --setup`, `--first-run`) — five stages, lists instead of questions (§18); every write through `handoff config` |
| §8 Textual | **deviated → stdlib curses**; see §9 |

## 6. What is not built, and the honest reason

- **Savings estimates** (§4): the measured half is built (§14). Comparing a
  worker that reports nothing (agy) against claude needs a dated price table,
  which would be the first inferred number in the project — a decision, not a
  missing feature.
- **A pace that remembers** (§15): the projection is one straight line through
  one reading, because that is all the cache keeps. A median over the last few
  readings of the same window would survive a quiet morning followed by a sweep,
  but it needs per-window history (a new file, a decision about when to drop it)
  and it is not built. Also not built: saying anything at the *run* level about a
  window that is heading over, and a `--quiet`/exit code a hook could gate on.
- **Benchmark-driven worker selection**: the design's end goal (§6) is
  recommendations rather than a table. Nothing reads the results back into
  `default_worker` yet, deliberately — one sweep on one brief is not evidence.
- **Marketplace** (§4): today it is "drop a file in `share/workers/`, then
  `handoff config add-worker <name>`". A registry is a product decision, not code.
- **A wizard that knows more than the CLI does**: the model half is closed
  (§18): `handoff models` asks the CLI's own listing command (`agy`, `opencode`),
  and where there is none the screen shows that CLI's own instructions and a box
  to type the ids into, so nothing is invented. Still not discoverable: a
  worker's plan *name* (only its allowance in dollars is stored) and an install
  command for a missing CLI (no adapter carries an install hint).
- **The monthly allowance in the setup screen** (§18): the line wizard asks it
  (`5/7 allowances`, `--user` `allowance.<worker>.{plan_usd,reset_day}`); the
  screen has no stage for it, so a TUI-only user sets it with
  `handoff init --wizard`/`W` or `handoff config --user set`. A sixth stage or a
  row in stage 4 is the change, and it is a decision (allowances are
  machine-level, stage 4 is repo-level data).
- **Section-scoped reconfiguration on the CLI** (`docs/wizard.md`'s "Additional
  Requirement"): not built as `handoff config workers|models|…` subcommands. The
  screen gives the same thing with its numbered stages (1-5 jump straight to
  one), and `handoff config set <key> <value>` covers a script; a per-section CLI
  surface is still an open design question, not missing code.
- **`handoff run`** (§7 lists it): not a subcommand. A run is `handoff <brief>`.
  Adding `handoff run <brief>` as an alias is a two-line change if the design's
  exact CLI surface matters.
- **TUI flags**: the Run view accepts none (`--commit`, `--worker`, `--model` are
  not reachable from the UI). Deliberate, and the reason it cannot do anything
  `handoff <brief>` cannot. See §10 if that should change.

## 7. Gotchas that already cost time

**Workers and adapters**

- **`claude` never worked until §14.** Its `adapter_parse` shipped with
  `$subtype` where the field is `.subtype`, so the jq program failed to compile,
  the normalisation was silently skipped, and every claude run came back as
  `FAILED 2 worker` with no tokens and no cost. Nothing in the suite ran that
  adapter: the quota tests exercise its hooks, and the adapter contract test
  covers codex and opencode. A fake CLI in `test/fake-bin/claude` closed it —
  **add a fake before trusting an adapter**, and read `last-run.json` after one
  real run of any new or edited adapter.

- An adapter wraps a *CLI*, not a provider. OpenRouter/xAI/Meta have no agent
  loop, so they are presets over `opencode` (`templates/*.sh`), not adapters.
- `codex exec resume` does **not** accept `--json` or `--output-schema` (verified
  on 0.172.0). Resume is a subcommand, so `adapter_help="exec"` tells `doctor`
  which help page to grep. A resumed codex round prints text; the adapter keeps
  it as the summary.
- `vibe --model` and `--thinking` are *new session only*; passing either with
  `--resume` is a usage error. The adapter skips them on resume.
- `vibe --max-price` is a no-op for Mistral-hosted models (priced 0). `--max-turns`
  and `--time-limit` are the brakes that hold. Vibe's `export.json` has
  `config.active_model` (the model actually used) but **no** provider.
- `opencode` needs no auth for its free models, has **no** turn or time cap (our
  `timeout` is the brake), and must never be given `--worktree`: the harness
  already provides one.
- `copilot` is documented flags only, never run here. It is untested, not wrong.
- Unfinished adapters ship `adapter_ready=0` and refuse to run; `doctor` warns on
  them. Keep that, or a template will pass for a working worker.
- Repo-local adapters are opt-in (`HANDOFF_ALLOW_REPO_WORKERS=1`) because sourcing
  one runs that repo's shell with your permissions.

**Bash and jq**

- **A reading is a snapshot.** Pairing a percentage with an elapsed time measured
  at *now* credits the whole window to the part of it that has passed — a 05:00
  reading projected from 09:00 came out far too low. `QUOTA_DERIVE` therefore
  measures elapsed time at the reading's own instant (`observed_epoch`, which the
  credits path already stamps with `used_at` for a typed figure and with `now`
  for the ledger) and only falls back to `now` when there is no stamp. Any new
  derivation off a reading has the same trap.
- **`QUOTA_DERIVE` is jq inside a single-quoted bash string**: one apostrophe
  anywhere in it — including inside a jq `#` comment — ends the string and breaks
  the whole CLI. Same for `QUOTA_NORMALIZE` and the other `*_DERIVE`-style
  literals. The suite catches it (`bash -n` and every quota test fail at once),
  but write "the reading is" instead of "the reading's" the first time.
- `IFS=$'\t' read` collapses empty fields (tab is IFS-whitespace) and shifted the
  Workers table once. TSV for `read` → use `\x1f` and `split("\u001f")` in jq.
- `local x` leaves `x` *unset*, not empty: `set -u` then fails. Initialise
  `local x=""`.
- Worse, `local a=.. b=$a` on one line expands `$a` while the local is still
  unset, and the command dies. One declaration per line — this bit again in
  `handoff config set` (`rest`, `field`, `name`).
- **`false // true` is `true` in jq.** `(.workers[$w].enabled // true) == false`
  was never true, so the TUI's disable toggle wrote a value nothing honoured.
  Use `.workers[$w].enabled == false`.
- `a || b && c` parses as `(a || b) && c` and silently overwrote a variable once.
  Use real `if` statements.
- `grep -qF -- "--flag"` needs the `--`, or grep eats the pattern as options.

**curses**

- Writing the bottom-right cell raises `addnwstr() ERR`. All writes go through a
  bounded `put()` / `put_raw()` helper. Also: never draw in the last column of the
  last row.
- `A_DIM` is not rendered by every terminal, so a dim line must never be the only
  signal — pair it with a word.
- Python coerces `LANG=C` to UTF-8 (PEP 538), so the locale **cannot** tell you
  what the terminal can draw. `HANDOFF_ASCII=1` is the escape hatch; the glyphs
  are chosen once and cached.

**TUI structure**

- Colour is the terminal's: `use_default_colors()` plus the ANSI foregrounds,
  never a background, so the user's theme is what shows. `NO_COLOR` disables
  colour; `--dump` never emits it. Colour pairs are initialised once
  (`state["style"]`), not per frame. The one licence taken with the palette is
  the pace bands (§15): five shades, 256-colour indices 118/226/214/196 when the
  terminal reports `COLORS >= 256`, folded onto yellow/yellow/red/red when it
  does not (`well-over` also goes bold, so the worst band stays distinct).
- Rendering is text with a one-character style marker at the start of a line
  (`\x01` head, `\x02` ok, `\x03` bad, `\x04` warn, `\x05` dim, `\x06` strong,
  `\x07`-`\x0a` the pace bands tight/on-time/over/well-over). `render()` maps
  marks to attributes for the screen and strips them for `--dump`, so there is
  one renderer and the tests see the screen's words.
- **A new marker needs two edits, not one**: add it to `MARKS` (so `plain()`
  strips it) *and* a branch in `attr_for()` (so it draws in colour). Miss the
  second and the line renders in the default colour in silence — nothing in the
  suite notices, because `--dump` strips marks before it looks.
- `table()` fits itself to the width: clip the widest column first (a branch
  name), and only drop whole columns from the right when nothing else fits.
  Dropping a numeric column beats cutting it — a clipped "83%" reads as another
  number.
- **View numbers are load-bearing in the tests.** The pty tests press `2`
  (Workers) and `4` (Run). Changing `VIEWS` means updating `test/run.sh`.
- Run scrolls its own log through `state["offset"]`; every other view scrolls the
  whole body. Do not apply both, or the log jumps twice per key.
- `--dump run` renders the *select* stage only. The confirm gate and the run need
  a pty, and the test asserts on `usage.csv`, not on the screen: `n` leaves no
  worktree and no usage row, `y` writes a `PASS` row.
- The Run view adds **no flags**: it runs exactly `handoff <brief>`, and shows the
  plan from `--dry-run --json` rather than composing one. Anything it computes
  itself would eventually disagree with the CLI.
- The child's stdout goes to a temp file, not a pipe, with
  `start_new_session=True`. A pipe would start failing (and the worker would die
  mid-worktree) the moment the TUI quit; a file means quitting leaves the run
  alone. That is also why the view tails the file instead of reading a pipe.
- A styled table row is `(mark, cells)`; test the *shape*
  (`isinstance(row[1], (list, tuple))`), not the mark, because `""` is a valid
  mark and `"" in MARKS` is False — treating a row as data gave an IndexError.

**`handoff config` (the only writer)**

- Every jq filter is a literal from a `case`; the value travels as `--arg` /
  `--argjson`, and worker names/fields are validated by pattern first. Never
  interpolate a key into a filter — that is the injection.
- It writes to a temp file, re-parses it, then `cat`s over the config. `mv` would
  replace the inode and its permissions; the test pins mode 640.
- `add-worker` refuses a name with no adapter file, so a config entry can never
  pretend to be an installed worker. Removing an entry leaves the adapter file.
- `set ... <empty>` deletes the key so the adapter default returns.
- `enabled: false` is enforced in the run path (exit 3 with the fix spelled out)
  and warned about by `doctor` when it is the default worker.

**Harness internals**

- A run happens in `.handoff/worktrees/<branch with / → _>`; artifacts go to
  `.handoff/runs/<branch key>/` so two parallel runs cannot overwrite each other.
  Every artifact path the worker touches must be absolute (`$ART`, `$RUN_DIR`).
- A branch from the pre-worktree era has no worktree and is refused (exit 3) with
  the `git worktree add` command to fix it. Do not silently reuse it.
- `.handoff/` must be gitignored or the run refuses to start.
- Cost honesty: `cost_usd` 0 with the column present renders `$0.00` (free model);
  a missing column renders `-`. Never fill a gap with an estimate.
- `usage.csv` new columns are appended and looked up by header name, so old rows
  keep working. Adding a column means: append to the header, add a migration
  `sed`, write the value, and teach `handoff-report`.
- Token accounting differs per CLI: `opencode` reports `input` and `cache.read`
  as disjoint, `vibe` folds cache into `input_tokens`. Cross-worker token totals
  are therefore **not** comparable yet; cost is. Normalising this is an open
  decision (§10).

**Environment**

- `~/.local/share/uv/tools/mistral-vibe/.../vibe` holds Vibe's source: read
  `app_server/run_export.py` for outcome names (`turn_limit`, `deadline`,
  `token_limit`, `price_limit`, `length`, `refusal`) before trusting a guess.
- `~/Projects/styli` is the real-world test bed: 23 logged runs, old 14-column
  CSV, 23 briefs in `.handoff/`, stale `forbidden[]` entries. Every view was
  checked against it, not only against the fixtures.
- This sandbox is `TERM=dumb`, so interactive TUI work needs `script(1)`; force a
  size with `script -qec "stty rows 40 cols 120; ..."`.
- The pty tests are the slowest part of the suite (a run takes ~8s of `sleep`).

**Quota (added after the TUI work)**

- Where the numbers come from, verified on this machine: `codex` writes
  `rate_limits.{primary,secondary}` (`used_percent`, `window_minutes`,
  `resets_at` as epoch) plus a `credits` block into every rollout JSONL — field
  names checked against the strings in codex-cli 0.172.0, no sessions existed
  here to read. `claude` answers
  `api.anthropic.com/api/oauth/usage` with `five_hour`, `seven_day` and
  `extra_usage` (`utilization*`, `resets_at`, `monthly_limit`/`used_credits`) and
  only logs `rate_limit_info` when a limit is hit. `agy` refreshes quota over
  gRPC (`fetchQuotaStatus` / `retrieveUserQuotaSummary`) for its own screen and
  writes nothing — but a third-party CLI, `antigravity-usage` (npm, MIT, v0.2.9),
  prints the same numbers as JSON, and `share/workers/agy.sh` asks it. That shape
  was read from the packed tarball (`package/dist/index.js`) without executing the
  package: `promptCredits.{available,monthly,usedPercentage,remainingPercentage}`
  plus `models[].{modelId,label,remainingPercentage,isExhausted,resetTime}`. **Both
  percentages are fractions (0..1)**, so they are multiplied once, and
  `promptCredits` becomes the monthly window while the *tightest* model becomes a
  rolling one — that is the model that will stop a run first. Verified against the
  real account afterwards, which corrected the tarball reading: only
  `--method local` (the IDE's server) fills in `promptCredits` and
  `remainingPercentage`; the `google` method, which is what answers here, returns
  five models with `isExhausted` and `resetTime` and no percentage whatsoever.
  The package prints `N/A` for that third state and `❌ EXHAUSTED` for a spent
  model, so `N/A` is not the tool's own exhausted wording — but the user reads it
  as "no usage remaining", which is the reading implemented: 0% left, with the
  reset and a note saying the number came from `n/a` and not from a percentage.
  A field in the package's source is not a field the endpoint promises, and the
  three shapes (`promptCredits`, a real fraction, none of the above) are all
  tested. The helper is
  installed on this machine (v0.2.9, `~/.npm-global/bin/antigravity-usage`), but
  not logged in yet: `antigravity-usage quota --json` exits 1 with "Antigravity is not
  running and you are not logged in", and the probe now passes that sentence
  through instead of guessing. Without the helper the row is still a stated gap
  that names `npm install -g antigravity-usage`. `vibe` has no volume/window surface at all.
  OpenRouter has a documented `api/v1/credits`, and Mistral's billing endpoint
  (above) turned out to exist too, with the key Vibe already stores.
  `copilot` was the last gap: GitHub's undocumented `copilot_internal/user`
  answers with the premium-request quota (2026-12-04; the SDK's
  `account.getQuota` is the official route but needs an SDK program).
- The rule survived: a worker with no source says so. Never draw a bar for an
  unknown percentage, and never let a gap read as zero — the Workers panel says
  "nothing published" rather than "live".
- **Quota is per machine, not per repo** — this was the design correction that
  came out of using it: a percentage that changed when you `cd` was nonsense,
  because the allowance belongs to the worker's account. Settings live in
  `$XDG_CONFIG_HOME/handoff/config.json` (`handoff config --user set
  quota.mode|quota.ttl`), resolution is env (`HANDOFF_QUOTA_MODE`) → repo
  override → user file → default `live`, and the cache is one file for the machine
  (`$XDG_CACHE_HOME/handoff/quota.json`). A repo's `.handoff.json` still wins over
  the user file, for a shared checkout that must never probe.
- Live is the default because otherwise nothing shows: the first look in a fresh
  repo was an empty table, which is a broken feature, not a cautious one. `--local`
  / `HANDOFF_QUOTA_MODE=local` / `config --user set quota.mode local` switch it
  off, and the token is read, used as a header, and never printed (a test greps
  the output for it).
- Cache entries with no windows (a gap or a failed probe) expire after 15s, not
  the full ttl: absence is cheap to prove again, and a shared machine cache was
  otherwise pinning "no quota source" for a minute across unrelated runs.
- `status` runs the same command, so the TUI cannot disagree with the CLI.
- The suite exports `HANDOFF_QUOTA_MODE=local` plus its own `XDG_CONFIG_HOME` and
  `XDG_CACHE_HOME`, and each quota case gets its own cache dir: without that, one
  case's gap hid the next case's reading and the suite would have reached the
  network.
- Percentage arithmetic is rounded in the core (`((100 - used) * 100 | round) /
  100`): `100 - 90.6` is `9.400000000000006`, and twelve decimals is noise
  pretending to be precision.
- A failed probe is kept as a sentence in `reason` ("usage endpoint returned HTTP
  401") and the on-disk reading is still shown. Do not throw the file reading away
  because the network said no.
- Two bash traps, both real: `var="$(failing)"` under `set -e` kills the
  background subshell silently (the worker disappears from the table — six
  expected, four printed), so guard every hook call with `|| rc=$?`; and with
  `set -o pipefail`, `note="$(hook 2>&1 >/dev/null | head -1)" || note=""` erases
  the message it just captured, because the pipeline inherits the hook's failure.
  `|| true` there, not `|| note=""`.
- `label` is reserved in jq (`label $out | ...`), so a function named `label`
  fails to compile. It is `wlabel` in the adapters.
- In the tests, an extensionless script needs
  `SourceFileLoader` + `spec_from_loader`: `spec_from_file_location` returns
  `None` for `bin/handoff-tui`, and `.loader` then raises. The panel rendering is
  tested that way because a `--dump` can only ever show the selected worker.
- **Responsiveness was a real bug, not a feeling.** Three things were doing
  provider work inside a display path: `status` called `quota` live (agy's helper
  alone is 864ms, Mistral's billing 187ms), `doctor` did the same from inside
  `status`, and claude's offline hook grepped every session file from the top
  (~900ms over 60MB files). The fix is a separation of concerns: `quota
  --cached` answers from the machine cache with each reading's own age, `status`
  and `doctor` use it, nothing probes from a drawing path, and the TUI runs
  `status` in a thread after the first frame (which is synchronous, ~200ms).
  claude's hook now reads the last matching line of the newest session files with
  `tac` (milliseconds) and says so when there is none, instead of resurfacing a
  week-old closed window. Numbers: status 2431ms → 206ms cold, doctor 1186ms →
  100ms, TUI boot 574ms → 240ms.
- The TUI's idle tick is 1000ms (was `-1`) so the countdowns move, and the quota
  object alone is refetched every `QUOTA_REFRESH_S` (30s) on a daemon thread.
  Do not refetch the whole `status` on that tick: it re-runs `doctor` and git.

**The machine layer, and what it moved out of repos**

An allowance, a model choice and "I have this CLI installed" are facts about the
machine, not the project. So there are two config files now, and the repo file
overrides the machine file key by key:

| machine (`$XDG_CONFIG_HOME/handoff/config.json`, `config --user`) | repo (`.handoff.json`) |
| --- | --- |
| `default_worker`, `workers.*` (command, model, effort, max_turns, max_price, enabled) | `forbidden`, `refuse_if_exists`, `allow_refuse_env` |
| `timeouts.*`, `continue.*`, `warnings.*`, `preflight.*` | `branch_prefix`, `worker_card` |
| `quota.*`, `credits.*` | `quota.*` / `workers.*` as deliberate overrides |

`USER_KEYS` in `bin/handoff` is the allowlist: without it a stray `forbidden` in a
user file would silently protect every repository on the machine. `effective_config`
merges (`$user * $repo`, repo wins) and `cfg_merged` writes the result to one temp
file per process, removed by `on_exit`, so every existing `jq ... "$CONFIG_FILE"`
reader keeps working unchanged; the run path, `status`, `doctor` and `quota` were
the only call sites to retarget. Messages still print the *repo* path.

The audit that prompted this, from `~/Projects/styli` (the real-world repo): of
its 9 top-level keys, 5 were machine facts (`default_worker`, `workers`,
`timeouts`, `warnings`, `preflight`) and 4 were genuinely repo-level
(`forbidden`, `refuse_if_exists`, `allow_refuse_env`, `branch_prefix`).

**Credits: the one place a number may be typed**

`credits.<worker|provider>.{monthly_usd,used_usd,reset_day,note}` in the machine
file, plus `$XDG_STATE_HOME/handoff/spend.csv`, which every run appends to. The
window is built from the first of: a provider probe (already a window), the typed
`used_usd` (stamped with `used_at` on write), or the ledger sum for the cycle.
`used_usd` wins over the ledger, a worker key wins over its provider key, and the
`note` says which of the three produced the number — "you entered this on
2026-12-03" or "handoff runs only". Staleness (`age_s > ttl`) is only ever
claimed for probe windows: a dated entry is not a stale reading, so a typed figure
must not be painted with that brush.

The cycle is computed from `reset_day` (1–28, `quota_cycle`), and the ledger is
CSV with comma-stripped fields — the repo path can contain anything else.

What is *not* available, checked rather than assumed: `copilot` has no surface a
CLI can read, so its figure has to be typed. `vibe` looked like the same story —
`vibe config` has only `schema`, and `export.json` carries per-run cost with
Mistral-hosted models priced 0 — but the **API key Vibe already uses reads the
budget behind the plan**:

```text
GET https://api.mistral.ai/v1/billing/budget      (Bearer $MISTRAL_API_KEY)
{"vibe_budget": {"usage_percentage": 4.586, "initial_budget": 150.0,
                 "currency": "USD", "reset_at": "2027-01-01T00:00:00Z",
                 "payg_enabled": false},
 "api_budget":  {"usage_percentage": 0.0, "initial_budget": 15.0, ...}}
```

Verified against this account: HTTP 200, `usage_percentage` is a **percentage**
(4.586 = 4.59%, the opposite of antigravity-usage's fractions), `reset_at` is the
next cycle boundary (so the window is monthly), and the key is now read from
`MISTRAL_API_KEY` or `$VIBE_HOME/.env` and never printed. The two siblings are
separate windows: the plan's budget always, pay-as-you-go only once something has
been spent on it — which is the "pure api calls just track cost" case. The typed
`credits.*` figure stays as the next in the trust order for a plan with no such
endpoint, and is only as fresh as its `used_at`, which is why every row prints the
age and the note says "you entered this on …".

Two bugs this surfaced by using it against the real account, both fixed:

- Every **failed** probe sent **two** requests, because the message was read by
  running the hook a second time. It now runs once with stdout and stderr split
  into two temp files: one request, whatever the outcome.
- A throttle was retried on the next repaint. The endpoint answered **HTTP 429**
  after a session of testing, and the entry now carries `cache_ttl_s: 300` when the
  failure mentions 429/rate-limit, so a repaint cannot turn a throttle into a
  hammer. The row still shows the on-disk reading, with the 429 as its `reason`.

A per-entry `cache_ttl_s` beats the global ttl, which is also how a gap (no
windows) expires in 15s: one field, three lifetimes — reading, gap, backoff.

Why the ledger exists at all: `handoff-report` sums one repo's `usage.csv`, but a
monthly allowance spans every repo, so the sum has to live somewhere machine-wide.
It is a floor, not a meter: it counts the runs handoff made, and Vibe prices
Mistral-hosted models at 0 anyway, so a subscription figure will usually have to
be typed. That is why the wizard step is planned rather than pretended (§8).

## 8. Next steps, in the order I would do them

1. **The estimate and the tally** — the two things the user asked for by name
   (§17), and the reason the price table exists. `docs/savingsnext.md` §1–§2 has
   the rules (measured wins, `~$0.31`, `measured_usd`/`estimated_usd` never
   summed, cache unpriced → excluded, the claude baseline model named or nothing)
   and the homes (benchmark `saved`, `handoff-report`, `status`, Overview).
   `handoff prices --tokens` is already the primitive to build it on.
2. **Recommendations** over the sweep data, then the **Marketplace** — both
   specified in `docs/savingsnext.md` §3 (3 samples, pass rate before cost,
   `Category:` in the brief, never writing `default_worker`; the registry is a
   product decision).
3. **A pace with a memory** (§15) if the projection matters more: one straight
   line through one reading is all the cache keeps.

## 9. Conventions

- Bash + jq on the plugin path; **no new dependencies** on that path (`python3`
  is required only by `handoff-tui`). This is why the TUI is stdlib `curses`
  rather than the design's Textual: §10 says a plugin-only user must not need it.
- Every new behaviour gets a test in `test/run.sh` with a fake worker; every new
  JSON field needs a consumer. Run the suite before and after.
- Bump `version` in `.claude-plugin/plugin.json` per release (currently 1.17.0).
- Commit style: imperative subject, body explaining *why* and the bug found, then
  the trailer:
  `Generated by Mistral Vibe.` / `Co-Authored-By: Mistral Vibe <vibe@mistral.ai>`
- Do not publish. `origin` is `Braydenp006/handoff` and currently matches local
  `main`; pushing, tagging or releasing is the user's call, not the agent's.
- `noteforme.txt` and `docs/` are gitignored working notes. `docs/TUI-DESIGN.md`
  is already tracked (committed before the ignore rule) and is deliberately kept
  in version control as the spec; if that is not wanted, it needs
  `git rm --cached docs/TUI-DESIGN.md`.

## 10. Open decisions for the user

- **Token normalisation**: force every adapter to report `total = input + output`
  and cache separately (would need recomputing `vibe`'s numbers), or leave the
  columns as each CLI reports them and compare cost only?
- **TUI flags**: the Run view deliberately accepts none, so it cannot commit,
  prune or force. Should it grow toggles for `--worker` / `--model` / `--commit`
  (each one is a new confirmation to design), or stay a one-command surface?
- **`x` to remove a worker from the config** asks for a second press rather than
  a dialog. If removal should not be in the UI at all, it is a two-line delete.
- **Core language**: the design suggests Python + Textual for the whole product.
  Right now the core is bash and the TUI is Python. If the core ever moves to
  Python, do it as its own change with `test/run.sh` as the safety net — 125 tests
  and a stable JSON interface are what make that survivable.
- **Quota probes**: settled as **live by default** (`quota.mode live`, 60s ttl),
  with `--local` / `--cached` / `HANDOFF_QUOTA_MODE` for the cases where a
  request must not be spent. Four of six workers now answer: codex from its own
  rollout JSONL, claude from its OAuth usage endpoint (429-prone; 300s backoff),
  opencode from OpenRouter credits, vibe from `api.mistral.ai/v1/billing/budget`,
  and agy through the optional `antigravity-usage` helper. `copilot` is the one
  stated gap. If a source breaks, `doctor` says `N of M workers report an
  allowance` and the row shows the failure sentence; nothing else changes.
- **Benchmark sweeps are serial.** Deliberate: a parallel sweep measures
  contention and makes median time incomparable. `--parallel N` is a small change
  if wall-clock ever matters more than an honest number.
- **A sweep leaves one worktree and one branch per sample**, because the diff is
  the evidence of quality. Nothing removes them for you; `handoff prune` keeps a
  worktree with uncommitted work, and the branch is the review unit. If a sweep
  should clean up after itself, that is a `--clean` flag and a decision about
  throwing away the diffs.
- **`--models` is one list for every worker**, so a sweep can ask agy for a
  Mistral model id. The engine does not police model names (the CLI answers or
  fails per sample, and that failure is recorded as an error sample); a per-worker
  model map is an option if that noise ever gets in the way.
- **The sweep's worker set is a fact, not a choice**: the Benchmarks tab sweeps
  every installed, ready and enabled worker with its configured model, and shows
  the resolved list on the confirmation screen. If picking a subset per sweep
  (a `--models` list too, or a checkbox over workers) is wanted, that is a new
  selection surface and a new confirmation — the same decision as Run's flags.
- **The quota pace is one straight line through one reading.** It is honest
  arithmetic over facts the provider published, and it is wrong whenever the rest
  of the window is not like the part already spent (a quiet morning, a sweep in
  the afternoon). Alternatives if that ever bites: a median over the last N
  readings of the same window (needs history the cache does not keep), or an
  explicit "you are 117% of plan" warning at the *run* level instead of the
  window level. Neither is built.
- **The pace bands are the first place this product spends more than one colour
  on one idea** (five shades: green, green-yellow, yellow, orange, red). On a
  terminal that reports 256 colours they are the real shades; on eight colours
  they fold to green/yellow/red, and `well-over` also goes bold so the worst band
  is still distinguishable. If you would rather have the palette rule back
  unbroken, folding to three bands everywhere is a one-line change in
  `PACE_MARKS` + `init_style`.
- **Publishing**: `noteforme.txt` has the marketplace/publish instructions; none
  of it has been executed from here.

## 11. Session log — 2026-12-03, the quota-source session

Ten commits, none pushed, in order: `3e28146` (quota core, adapter hooks, TUI
bars) → `626ea41` (machine-level settings, live default) → `c322e07` (config
layering, credits, per-machine ledger) → `4623d44` (one request per probe, 429
backoff) → `2546ca6` (agy reads `antigravity-usage`) → `15c1cbe` (install-free
default, documented optional dependency, path override) → `84e60d6` (Mistral
billing endpoint, agy's real shape, `n/a` surfaced honestly) → `0061cdb` (`n/a`
as untouched) → `5b4e7d4` (`n/a` as no quota left, the user's reading) →
`8580364` (nothing probes from a repaint).

- **Allowances are machine facts.** `quota.*` and `credits.*` live in
  `$XDG_CONFIG_HOME/handoff/config.json`, merged *under* a repo's `.handoff.json`
  (repo wins, deliberately). One cache for the machine
  (`$XDG_CACHE_HOME/handoff/quota.json`); the ledger is
  `$XDG_STATE_HOME/handoff/spend.csv`.
- **Sources, verified against the real accounts rather than assumed:**
  codex rollout JSONL `rate_limits.{primary,secondary}`; claude
  `api.anthropic.com/api/oauth/usage` (`five_hour`, `seven_day`, `extra_usage`;
  it 429s on this machine, hence the backoff and the stale-labelled fallback);
  opencode OpenRouter `api/v1/credits`; vibe
  `api.mistral.ai/v1/billing/budget` (percentage, not a fraction: `vibe_budget`
  $150 with `reset_at`, plus a `api_budget` pay-as-you-go sibling that only gets
  a line once it is spent); agy `antigravity-usage quota --json`.
- **agy is the awkward one.** Its adapter asks a third-party CLI, so the probe
  may shell out — but it installs nothing ("not installed; npm install -g
  antigravity-usage"), and `HANDOFF_ANTIGRAVITY_USAGE` points at a specific
  binary. Its percentages are **fractions** and only appear on `--method local`
  (the IDE's server). On `google`, the shape is `isExhausted` + `resetTime` and
  the numbers are absent; the package prints `N/A` for that, separately from its
  `❌ EXHAUSTED` wording. **The user's reading, implemented: `N/A` means no usage
  remaining → 0% left**, with the note carrying the provenance. Revisit if agy
  starts refusing runs while the bar still says 0% and the account looks fine.
- **Never a number nobody published.** A worker with no source says so; `credits.*`
  (typed, stamped `used_at`) and the run ledger ("handoff runs only") are the
  fallbacks, in that order after a probe.
- **Performance was a real bug** (`8580364`): `status` probed live (agy 864ms,
  Mistral 187ms), `doctor` did the same from inside `status`, and claude's
  offline hook grepped every 60MB session file from the top (~900ms). Now
  `quota --cached` answers from the cache with each reading's own age, `status`
  and `doctor` use it, claude reads the tail of the newest sessions with `tac`,
  and the TUI's loads run in a thread after a synchronous first frame.
  `status` 2431→206ms, `doctor` 1186→100ms, TUI boot 574→240ms.
- **Still not built:** benchmark engine (§8.1), Benchmark view (§8.2), wizard
  (§8.3), Savings/Marketplace (§8.4). `docs/TUI-DESIGN.md` still carries the
  Planned entries.

## 12. Session log — 2026-12-03, the benchmark-engine session

One commit (`e663245`), not pushed, version 1.14.0, tests 103 → 113.

- **The engine is a wrapper, not a second path.** A sample is
  `handoff <brief> --worker W --model M --branch ...` run by the core, so it
  inherits the worktree isolation, the guards, the acceptance command and the
  usage row. `bench_invoke` is the only place that composes that command, so the
  pre-spend plan check, `--dry-run` and the sweep cannot ask for different things.
  Nothing in the engine decides pass/fail: the core's verdict and exit code do.
- **One branch and worktree per sample**, named
  `<branch_prefix>bench-<id>-<worker>-<model-slug>[-r<n>]`. The diffs are the
  evidence of quality, so a sweep leaves them and never deletes a branch. The id
  is `<UTC timestamp>-<brief slug>`, which keeps `list` sorted and makes sweeps of
  the same brief distinct.
- **`.handoff/benchmarks/<id>/`**: `manifest.json` (what was asked, plus one row
  per sample with its branch, exit code, verdict and stored object) and
  `runs/<n>.json` (the core's own JSON, unmodified). The manifest is written
  first and updated per sample, so an interrupted sweep still renders — an
  unfinished sample shows `0/0*` and a footnote instead of counting as a failure.
- **Cost is `n/a` unless the worker reported one.** The core writes `0` into its
  JSON either way, so `bench_doc` reads `.handoff/runs/<branch>/last-run.json`
  and asks `has("cost_usd")`; a free model still prints `$0.00`, an unreported one
  `n/a`. Read at aggregation time, not stored, so there is one source for it.
- **The usage row is a second opinion.** Each sample is joined to `usage.csv` by
  branch (awk, header-looked-up) and the table prints `agrees` / `DIFFERS` /
  `no row`, with a warning line when anything disagrees. This is the same
  report-vs-diff instinct as a normal run: the object is a claim, the log is the
  record.
- **Nothing is spent before the plan resolves.** The first combination's
  `--dry-run` runs first; a brief without `Acceptance:` now costs milliseconds and
  leaves no worktree, which is what makes a sweep safe to typo.
- **Exit code is the worst sample's**, with a run's own precedence: 4 forbidden,
  then 2 worker/setup, then 1 acceptance, else 0. A worker error does not stop the
  other combinations — a matrix with a hole in it is more useful than an abort.
- **Serial on purpose.** A parallel sweep measures contention, and median time is
  the number people will read. `--parallel` is in §10 if that ever changes.
- **Four bugs in the new code, all caught by the tests before the commit**:
  `benchmark list` asked jq for `@tsv` on a bare header string; a single-match
  prefix search counted zero because `printf '%s'` dropped the trailing newline
  `wc -l` needs; a failed worker's empty `last-run.json` yielded `""` for
  `--argjson`, which jq rejects; and `totals.errors` counted every *passed* run
  because it tested the exit code without testing the verdict.
- **The tests that matter**: a `--dry-run` that leaves no directory, worktree or
  usage row; one branch/worktree/stored object/usage row per combination; cost
  `n/a` for agy against `$0.00` for vibe; a usage row edited behind the engine's
  back showing `DIFFERS`; a pending sample marked rather than failed; the sweep's
  1/2 exit codes; `list` and `show` (including a prefix); and the refusals for an
  unknown worker, `--repeat 0`, a disabled worker and a brief with no acceptance.
- **Still not built:** the Benchmark view (§8.1), the wizard (§8.2), Savings and
  Marketplace (§8.3). The Planned tab in the TUI now says the engine exists and
  the screen does not, which is the honest state.

## 13. Session log — 2026-12-03, the benchmark-view session

One commit (`eecf3b0`), not pushed, version 1.15.0, tests 113 → 118.

- **A view over two calls, not a second aggregator.** Tab 5 renders
  `handoff benchmark list --json` (the index) and `handoff benchmark show --json`
  (the selected sweep). Pass rate, medians, cost and the `usage.csv` verdict all
  arrive computed; python only formats them. If the CLI's table and the screen
  ever disagree, that is a bug in one renderer of one object, not in two
  aggregations.
- **New tab at position 5**, so the keys are 1 Overview, 2 Workers, 3 History,
  4 Run, 5 Benchmarks, 6 Settings, 7 Planned. Run stays on 4 because it is the
  muscle memory and the pty tests drive it; Settings and Planned shifted. `?` and
  the ←/→ cycle follow `VIEWS`, so they moved with it.
- **The detail panel cannot show the wrong sweep.** The list is loaded together
  with the selected sweep's aggregation (`bench_fetch`), and a sweep whose doc is
  not the selected id renders "reading the selected sweep…" instead of another
  sweep's matrix. Selecting does not block: the load runs in a thread and the
  frame is drawn from what is already known.
- **Loading is lazy and cheap.** Nothing about benchmarks is in `status`; the
  two calls run only while tab 5 is open, on the tick after a selection change, a
  refresh, or a finished sweep (`BENCH_REFRESH_S = 15` otherwise). `--dump
  benchmarks` loads them synchronously, because a dump is one frame with no loop
  behind it.
- **`section_exact`, a new helper.** `section()` upper-cases its title, which is
  right for "WORKERS" and wrong for a benchmark id: the id is typed back into
  `handoff benchmark show <id>` and matched exactly. The detail rule keeps its
  case; everything else keeps shouting.
- **The one action is gated and composed of facts.** `b` → the brief list (the
  same `.handoff/*.md` scan Run uses) → the core's own
  `handoff benchmark <brief> --workers ... --dry-run` → a confirmation screen
  that prints the exact command and every sample it would run → `y`. The worker
  set is *installed, ready and enabled*, read from `status`; the model is each
  worker's configured one (`--models` is deliberately not passed). esc/n cancels
  and nothing is created.
- **`start_core` is now shared** by Run and Benchmarks: one child-process path,
  one log reader, one abort key, one "the log is a file so quitting does not kill
  the worker" guarantee. `run_is_busy` and the new `busy_label` know about both
  actions, so the title bar says what is actually running.
- **Cost reads as `-` here and `n/a` in the CLI** — the TUI's existing `money()`
  convention, documented on the screen ("'-' means it reported none, $0.00 means
  it ran free"). Same fact, two renderings.
- **The pty test had to disable the real CLIs.** `status` reports a worker as
  installed when its command is on `PATH`, and this machine has six of them, so a
  test sweep would have spent real quota. The test disables the four it does not
  fake, which also exercises the enabled filter the sweep relies on. Worth
  remembering for anything else that acts on "every ready worker".
- **The tests that matter**: `--dump benchmarks` renders the core's own numbers
  (a `-` cost, a `$0.00` cost, and `DIFFERS` after the usage log is edited), an
  empty repo says "no sweeps yet" and names the CLI, a 40-column frame stays
  inside 40 columns, and under a pty the gate spends nothing (no directory, no
  usage row) until `y`, after which exactly two samples and two usage rows exist.
- **Still not built:** the wizard (§8.1), savings/marketplace/recommendations
  (§8.2). The Planned tab now lists those and says the benchmark data exists but
  nothing reads it back into `default_worker` — one sweep is not evidence.

## 14. Session log — 2026-12-03, the savings session

One commit (`74fbb88`), not pushed, version 1.16.0, tests 118 → 121.

- **Savings is measured, not tabled.** The baseline is what `claude` reported for
  the same brief in the same sweep (the median across its samples), and a row's
  saving is that figure minus what the row reported. No price list, no
  extrapolation, no monthly projection: the number is per sample.
- **The claude adapter never worked.** `share/workers/claude.sh` shipped with
  `$subtype` where the JSON field is `.subtype`, so its jq program failed to
  compile, `adapter_parse` skipped the normalisation in silence, and every claude
  run — the expensive one — came back `FAILED 2 worker` with no tokens and no
  cost. Nothing ran that adapter in the suite: the quota tests exercise its
  hooks, and the adapter contract test covers codex and opencode. A fake
  `claude` in `test/fake-bin/` both proves the fix and is now the end-to-end test
  that was missing. This is the §7 lesson re-learned: a green suite is not proof
  that a CLI works.
- **A cheaper failure is not a saving.** A figure is claimed only where both
  sides reported a cost *and* both passed every sample they finished; otherwise
  the row says `n/a` and `n/a because: quality differs: 1/1 passed here, 0/1 with
  claude` explains it. Same instinct as report-vs-diff: the table is a claim, the
  work is the record.
- **Money was being rounded like a duration.** `round1` (one decimal) turned a
  genuine `$0.02` into `$0.00` in the cost column — pre-existing from §12, found
  the moment a two-cent worker met a fifty-cent baseline. Costs and savings now
  keep their value; only durations round.
- **The baseline row says `base`, not `$0.00`.** claude's own saving is not zero,
  it is not a comparison; `$0.00` would read as "no saving" for the reference.
- **`bench_doc` stopped carrying rendering defs.** It had a copy of `pad/lpad/
  line/money` from §12 that nothing used, which is why the first patch landed in
  the wrong function. One aggregator, one renderer, and now only the renderer
  formats.
- **`fake-bin/claude` respects `FAKE_CLAUDE_COST` and `FAKE_CLAUDE_NOOP`**: the
  first sets the reported cost, the second makes it a no-op that fails
  acceptance, which is how the quality rule is tested without pretending.
- **Tests that matter**: `.baseline` ($0.50, one sample) with vibe's saving
  `+$0.48` and `percent 96`; agy `n/a` with the reason; claude's own row `base`;
  the same figures in `--dump benchmarks`; and a sweep where claude costs $0.50,
  does nothing and fails, leaving the cheaper passing worker with `n/a` and the
  reason on both surfaces. Plus the older "no claude sample" and "reported no
  cost" reasons, which the table prints instead of a zero.
- **Still not built:** the wizard (§8.1), a price table so a worker that reports
  nothing can be compared, marketplace, recommendations. The Planned tab now
  says the measured half of savings is in tab 5 and the estimated half is a
  decision.

## 15. Session log — 2026-12-03, the pace session

One commit (`d6bc854`), not pushed, version 1.17.0, tests 121 → 125.

- **The formula the request came in with was dimensionally wrong**:
  `(used / days_in_cycle - days_left) * days_in_cycle` mixes a percentage with a
  duration. The projection asked for is the linear one,
  `used_pct × window_s ÷ elapsed_s` (i.e. used ÷ elapsed fraction), and that is
  what `QUOTA_DERIVE`'s `pace` computes. Correction stated to the user in the
  reply, not silently applied.
- **A reading is a snapshot, so the elapsed time is measured at the snapshot.**
  The naive version pairs the used% with `now`: a reading taken at 05:00 with the
  elapsed time of 09:00 credits two hours of spend to five and *understates* the
  rate. The observation instant is the window's own one where it has it
  (`observed_epoch`, which the credits path already stamps with `used_at` for a
  typed figure and with `now` for the ledger) and `now` only when there is none.
  With a 5h window, 1h left and a reading 10 minutes old, the honest elapsed is
  4h, so 20% used projects to 26% — and a test asserts exactly that number.
- **No number without a reason.** `pace.available: false` plus `reason` for: no
  percentage, a window with no length (prepaid balances), no reset time, a window
  that has rolled over, a reading older than its window, and under 5% of a window
  elapsed ("too early: 4.3% of the window has elapsed" — seen for real on this
  machine's vibe budget). The CLI prints `-`; the TUI's worker panel prints the
  reason, because "too early" and "no clock" are different news.
- **Bands, and why the row colour changed meaning.** `<85 comfortable`,
  `85–95 tight`, `95–105 on-time`, `105–125 over`, `>125 well-over`. A row is now
  coloured by its pace *when there is one* and by `quota_severity(left)`
  otherwise: 80% left two hours into a weekly window is not good news, and a bar
  alone cannot say that.
- **Colour, honestly.** Eight colours have no green-yellow and no orange, so the
  five bands fold onto green/yellow/red there; on a 256-colour terminal the marks
  use 118/226/214/196 and `well-over` also goes bold. This is the one place the
  palette principle bends, and it is documented in `docs/TUI-DESIGN.md`.
- **Where it lands:** `QUOTA_DERIVE` (core, one place, additive JSON), the
  `PACE` column + a three-line explanation under the table in `cmd_quota`, and in
  the TUI a `pace` column (only at width ≥ 84, so narrow terminals drop it rather
  than a number), two legend lines, a "at this pace 117% used by the reset (over)"
  sentence in the worker panel, and `quota_mark()`/`pace_cell()`/`pace_sentence()`
  helpers. `--dump`, `NO_COLOR` and `HANDOFF_ASCII` are unaffected: markers are
  stripped by `plain()` like every other.
- **Tests that matter**: a codex fixture stamped from the clock (20% used at 4h of
  5h → 26.1%, `comfortable`, elapsed 13800s) and the same fixture's weekly window
  at 100s elapsed → `too early`; a rolled-over window → its own reason; the CLI
  text carrying `26% comfortable` and the sentence; and `tui --dump overview`
  carrying the column and the legend. The assertions use ranges, because the
  fixture is built from the wall clock.
- **Still not built:** the wizard (§8.1), and the pace has no history — see the
  §10 decision about a median over readings.

## 16. Session log — 2026-12-03, the wizard session

The user asked for the installation wizard and what is left with savings. The
answers that shaped this: **the wizard starts on the first run of `handoff`** and
is reachable afterwards from Settings to set up more workers; **it runs an
install after a y/N** (never a login, never a paid run); and **savings goes next
to the dated price table** — not to savings over real runs, and not "leave it".

- **Where it lives.** `lib/handoff/init.sh`: `init_scaffold` is the old one-shot
  `init`, byte for byte, and `cmd_init` chooses. A terminal runs the wizard; a
  pipe, a script or CI keeps the scaffold, so nothing that used to be scriptable
  now blocks on a question. `--wizard` forces the interview (the answers come
  from stdin, which is how the tests drive it), `--yes` forces the scaffold,
  `--json` sends the interview to stderr and one object to stdout, `--force`
  replaces the config.
- **The first run.** `first_run_setup` in the same file, called from
  `dispatch_subcommand`'s `tui` branch (no args only) and from `startup` before
  `exec handoff-tui`. It is gated on `setup.completed_at` in the machine config,
  on both ends being a terminal, and on `HANDOFF_SKIP_WIZARD=1` not being set.
  The gate lives in the core, deliberately: `handoff-tui` run directly (as the
  pty tests do) is never ambushed by it.
- **One writer, still.** Every answer is `handoff config` (or `--user`): nothing
  new writes a file. That needed three keys the config did not have:
  `forbidden` and `refuse_if_exists` (comma- or space-separated, normalised by
  jq, absolute paths refused — a prefix match against a repo-relative write
  could never match `/etc`) and `setup.completed_at` (`--user` only).
- **In a repo vs not.** The starter `.handoff.json` is written before the first
  question (a repo-level write needs a file to write into), so an interrupted
  wizard still leaves a config a run accepts. In a repo the answers go to the
  repo file; with no repo they go to the machine file, including
  `default_worker`, and the repo steps say they are skipped.
- **What "already answered" means.** Not `workers | has(name)`: the scaffold
  lists every adapter with `{}`, which says "this provider exists". Every
  installed CLI is asked about, with the current state as the default, and "no"
  is written down as `enabled: false` instead of being forgotten — so an
  all-enter second run is a no-op (asserted with a sha256 of the repo config)
  without a marker scheme. Values are written only when they differ; a typed
  `used_usd` is never restamped by a re-run, because its date is the point.
- **Bounds before the write.** The wizard applies doctor's own rules
  (`timeouts.worker` 30–86400, `continue.rounds` 0–9) rather than letting a typo
  produce a config `handoff doctor` then rejects. Step 7 runs `doctor --json`
  and prints the failures plus the warning list.
- **The TUI.** `w` in any view runs `handoff init --wizard` with the terminal
  handed over (`curses.endwin()` → `subprocess.call` with inherited fds →
  `reset_prog_mode` → palette re-init). Refused while a run is in flight. The
  footer names it, Settings names it and shows the setup state, Overview says
  `setup is not finished` with the `needs` list when it is not, and the Planned
  view no longer lists a wizard — it lists what is actually left.
- **status** gained a `setup` object (`completed_at`, `completed`, `needs`), so
  no screen has to guess: needs are "no config on this machine", "this repo has
  no `.handoff.json`", "no worker CLI on PATH", "no allowance typed".
- **Tests** (11 new, 136 total, ~60s): the interview writes what it asked (both
  files, models, `enabled: false`, credits with its reset day); a second run
  keeps every answer and leaves the repo config identical; `q` keeps what was
  written and does not mark the machine set up; `--json` is one object on stdout;
  no repo still writes the machine file; `config set forbidden|refuse_if_exists`
  normalises and refuses an absolute path; `status` carries `setup`; the two
  screens say what is missing; and two pty cases — `handoff` on a fresh machine
  meets the wizard before the interface, and `w` hands the terminal over and
  takes it back. The wizard tests use a fake `antigravity-usage` (so the helper
  question is not npm-dependent) and a per-case `XDG_CONFIG_HOME`.
- **Gotchas met.** A pty is in canonical mode while the wizard asks, so a test
  that pipes `q` without `\r` hangs until the timeout — the TUI, in raw mode,
  takes a bare key. `yes '' | head -40` reports 141 under `pipefail` (the killed
  `yes`), and a command substitution strips trailing newlines, so the
  all-empty-answers fixture is a real file. `env $(wiz_env)` is how one case
  carries six variables through `$(...)` without a subshell.
- **Still not built:** the price table (§8.1), recommendations, the marketplace,
  a pace with memory. Nothing in this session touched savings.

## 17. Session log — 2026-12-03, the price-table session

The user asked for the dated price table, offered to have it in other currencies
(they picked the wizard's first-run behaviour last session; here they answered
three things: **currencies yes**, **estimating what claude would have cost is a
good idea**, **a running tally in money and claude tokens is good too**, and
"if you are not going to add those in this pass, write `docs/savingsnext.md`").
So: the table and the currency landed, and the estimate, the tally and
recommendations are specified in `docs/savingsnext.md` rather than half-built.

- **A price is typed, not shipped.** The design says "verifiable, date-stamped
  catalogue information"; there is no way to verify a vendor page from here, and a
  number invented in `share/prices.json` and stamped with today's date would be
  indistinguishable from a checked one. So `prices.<model>.{in,out,cache_read}`
  live in the machine config, written through `handoff config --user`, each write
  stamping `as_of`, and the table prints the age (`today`, `2528d`) and flags
  anything older than `--stale-days 90`. That is the honest version of a
  catalogue, and it is one writer.
- **`handoff prices`** (`lib/handoff/prices.sh`): the table of typed prices *and*
  every model a configured worker asks for (`not priced` — that row is the thing
  to fill in), `--tokens IN,OUT [--cache-read N]` for one arithmetic check, and
  `--json` with `currency`, `models[]` (USD number and display string side by
  side) and `estimate`.
- **Currency is presentation, and typed.** Vendors publish USD and every worker
  reports USD, so USD is what is stored. `currency.code` + `currency.per_usd` are
  typed and stamped like a price (`rate_at`), and nothing fetches a rate. With a
  code but no rate the figures stay in USD **with the `$` symbol** — the first
  version printed `CA$3.00` for an unconverted number, which is exactly the lie
  the note exists to prevent. Symbols are mapped (`$`, `CA$`, `€`, `£`, `¥`, `₹`,
  …) and fall back to the code. `--usd` ignores it for one look; the wizard asks
  in step 5 (`5/7 allowances`, after the per-worker questions, before them if no
  worker is configured); `status` carries `.currency` and `.prices`.
- **The estimate is a primitive, not a feature yet.** `prices --tokens` prices a
  token count in/out/cache separately and prints the price and its day. The
  benchmark `saved` column is unchanged: still measured-only, still `n/a` with a
  reason. `docs/savingsnext.md` says how the estimate plugs in (measured wins,
  `~$0.31`, `measured_usd`/`estimated_usd` never summed, cache unpriced →
  excluded), where the claude baseline model comes from (the sample's own
  `model_requested`, else `workers.claude.model`, else nothing), the tally
  (`--since`, passed runs only, `measured_rows`/`estimated_rows`, claude tokens
  as a fact rather than an estimate), and the recommendation rules (3 samples,
  pass rate before cost, `Category:` in the brief, never writing
  `default_worker`). It also notes the ledger's missing input/output split.
- **Tests** (6 new, 142 total, ~60s): the table lists typed and `not priced`
  rows with the `as_of` date; the estimate arithmetic in USD (`$0.3150` for
  40k/3k/500k on 3/15/0.3) and its refusal for an unpriced model; CAD with no
  rate (stays USD) then with 1.37 (`CA$4.11`, `CA$0.2261`) and `--usd`; the
  writer guards (no `--user`, a bad code, a zero rate); `status`/Settings carry
  the currency; a stale price is flagged. Every output is captured before it is
  grepped — `grep -q` closes the pipe and `pipefail` reports the writer's 141,
  which cost a debugging round here.
- **Docs**: `README.md` gained "Prices, and the money you read them in";
  `docs/TUI-DESIGN.md` has rows for the price table, the currency and the
  estimated half; the Planned view names `handoff prices` and points at
  `docs/savingsnext.md`.
- **Still not built:** the estimate, the tally, recommendations, the marketplace,
  a pace with memory. The wizard's own gaps (§16) are unchanged.

## 18. Session log — 2026-12-03, the setup-screen session

The user read `docs/wizard.md`, asked whether implementing it that way was better,
and then answered the questions in this order: ask the provider for its model
list instead of asking a person to type an id; make the wizard a small TUI screen
("nicer TUI setup like my doc said"); use `default` instead of `model` for the
default id; fetch the display rate instead of typing it; centre the screen, give
the cursor row a highlight, put a text box under each CLI's instructions, say what
each Execution setting does, and merge Execution with Safety; scroll a long model
list; and finally drop the Settings view into the setup section. **All of it is
built and green** — the gaps that remain are named at the end.

**The four slices, in the order they landed**

- **`handoff models`** (`lib/handoff/models.sh`, new) — `[--worker NAME] [--json]
  [--refresh]`, one adapter hook `adapter_models` per worker. `agy` answers from
  `agy models`; `opencode` from `opencode models`, which can take a while, so the
  probe is cached (30s TTL, `HANDOFF_MODELS_TTL`), a failure is cached for five
  minutes, and the whole question is bounded by `HANDOFF_MODELS_TIMEOUT` (30s).
  `claude`, `codex`, `copilot` and `vibe` have no listing command and say so —
  with the *why* and the way to set one — instead of being probed with something
  that would spend a request (`claude models` is a prompt, not a command). The
  answer distinguishes `listed`, `instructions`, `unavailable` and `unknown`;
  nothing is invented and no universal model list exists anywhere.
- **Several models per worker** — `workers.<w>.models[]` plus
  `workers.<w>.default`. The old `workers.<w>.model` is still read, and the first
  write of `default` migrates it, so an existing config keeps running. `status`
  carries `default_model` and `models`; the Workers view's `M` cycles the
  configured ids; `handoff prices` covers every configured model, not just the
  default.
- **The wizard asks the CLI** — the line interview's model question is answered
  from `handoff models` (pick by number, `all`, one as the default), and a CLI
  with no listing command gets its instructions plus typed ids, after three
  retries keeps what it has.
- **The completion gate** — `setup.completed_at` is written only when `doctor`
  reports no required failure; `handoff init --finish [--json]` is that gate as a
  command, and it answers `done`, `done-with-warnings` or `incomplete`, so the
  line wizard and the screen cannot disagree.

**Then two things the screen exposed**

- **The rate is fetched, not typed** (`lib/handoff/currency.sh`, new):
  `handoff currency [CODE] [--json] [--refresh]` reads the ECB daily reference
  XML with `curl` (`HANDOFF_FX_URL` overridable, which is how the tests stay off
  the network), caches it for 24h, handles EUR as the inverse, and records
  `currency.source` as `ecb`; a typed rate still wins (`typed`). Choosing USD
  drops the rate and its source (that `del(.currency.per_usd)` inside
  `.currency = …` deleted nothing — fixed). `doctor` warns on a missing rate and
  on one that has aged.
- **The screen** (`lib/tui/setup.py`, new): five stages — Environment, Workers,
  Models, Execution, Review. Execution holds run behaviour *and* guardrails
  (`default_worker`, `timeouts.worker`, `continue.rounds`, `continue.budget`,
  `forbidden`, `refuse_if_exists`, `branch_prefix`) with one line under the table
  saying what the selected setting does; Safety is not a stage of its own. The
  form is drawn as one centred column (`SETUP_WIDTH` 92) and the cursor row is
  drawn in reverse video (`S_PICK`, a mark that is an attribute, not a colour, so
  a table and a submenu highlight the same way). Keys: `1-5` jump, `←/→/tab`
  step, `↑/↓/j/k` move, `space` acts, `e` edits, `enter` next/apply, `q` closes.

**What the screen does that a line of questions cannot**

- **The catalogue is asked in the background.** Entering Models starts one thread
  per enabled worker, the row reads `asking the CLI…`, and the list appears when
  the answer lands — the stage opens in ~0.00s against a 2s listing command.
  `sync()` rebuilds the cursor rows when an answer arrives while keeping the
  cursor on the same row.
- **A box under the instructions.** A CLI with no listing command renders its own
  instructions, then `ids [ … ]`: prefilled with what is chosen, typed in place,
  `enter` saves, `esc` cancels, empty means the CLI's own default (and clearing it
  removes `models`/`default` rather than storing an empty id).
- **The body scrolls.** A stage taller than the terminal is a window around the
  cursor with `… N line(s) above/below`; tabs, the plan count and the hints stay
  pinned. opencode's catalogue is the reason, and it was verified at 24 rows.
- **One curses session for a first run.** `handoff-tui --first-run` opens on the
  wizard and continues into the interface in the same process; `--setup` is the
  wizard alone. Two sessions back to back (which is what the first cut did) lost a
  keystroke in the gap and looked like a hang. `q` in `--setup` now leaves at once
  instead of drawing an interface frame and waiting for a second key.
- **The Settings view is gone.** Six tabs: Overview, Workers, History, Run,
  Benchmarks, Planned. Stage 1 carries its read-only facts (config path and
  validity, setup state and needs, currency with its source, priced models,
  doctor), `continue.budget` became a row in stage 4, and worktrees were already
  in Overview. `handoff-tui --dump settings` answers `error: unknown view`,
  `--dump setup --stage N` is 1..5, and Overview's hint is `press w, or run
  handoff init`.

**Gotchas met (cost a round each)**

- **`curses.curs_set(0)` raises `_curses.error` on `TERM=dumb`** — a traceback out
  of `curses.wrapper`, not a slow screen. It is now wrapped, and `handoff-tui`
  refuses a dumb/unset `TERM` with one line instead.
- **The first-run path built the `Setup` itself** instead of going through
  `open_setup()`, so the starter `.handoff.json` was never written and the wizard
  offered a machine it could not configure (`config: missing`). It scaffolds
  first now, exactly like `w`.
- **A pty snapshot is a diff, not a transcript.** Greps for `SETUP`/`SYSTEM` on a
  redrawn frame are flaky (the terminal may emit only `…YSTEM`); the tests assert
  on content the frame draws fresh (`setup closed`, `1 Environment`, `6 Planned`)
  and on the reverse-video run for the highlight.
- **A python heredoc inside a bash heredoc with the same delimiter** truncates the
  patch mid-write; `/tmp` harnesses that borrow `test/run.sh` lines must set
  `ROOT` themselves (`BASH_SOURCE` points at `/tmp`).
- **`grep -qF 'a\|b'`** is a literal `a\|b` with `-F`; use `-E`. And a command
  substitution whose last command exits non-zero (`--dump settings` exits 2) stops
  the whole suite under `set -e`; `|| true` inside the substitution is the fix.

**Tests** (31 new since §17, **173 pass, 0 fail**): the model command and its
cache (`agy` listed, instructions for the rest, an uninstalled CLI never asked);
the multi-model schema and the `model` → `default` migration; the wizard's model
question and the completion gate (`done`/`done-with-warnings`/`incomplete`); the
currency fetch against a local ECB fixture, a typed rate winning, USD dropping the
rate, `doctor`'s two warnings; **the screen**: every stage dumped without a
terminal, the ids box writing `models` and `default`, the Models stage opening
before a slow CLI answers, a 24-id list scrolling to the cursor, `--dump settings`
gone, applying through `handoff config` + `init --finish` and marking the machine,
refusing to mark a failing setup; and the pty cases — the first run meets the
wizard and continues into the interface, `--setup` alone exits on one `q`, `w`
opens and closes the screen, `W` hands over to the line interview, the footer has
no Settings tab.

**State: uncommitted.** `README.md`, `lib/tui/{cli,screen,setup,views,style}.py`,
`test/run.sh`, `test/try-wizard.sh` (modified) and `lib/handoff/currency.sh`,
`lib/tui/setup.py` (new; `setup.py` was added in this session and is untracked).
`test/try-wizard.sh` is the way to try it by hand without touching the real
machine config: it builds a throwaway repo, points `XDG_CONFIG_HOME`/`CACHE`/
`STATE` beside it, opens the screen (`--keep` leaves the sandbox, `--line` runs the
old interview). The user has not authorised a commit.

**What is still open on the wizard** (the honest list): the monthly allowance is
only in the line interview (§6); `docs/wizard.md`'s section-scoped CLI
(`handoff config workers|models|…`) does not exist — the screen's numbered stages
are the answer for a person, `handoff config set` for a script; and a worker CLI
that is missing still cannot be installed by the wizard (no adapter carries an
install hint).

## 19. Session log — 2026-12-04, the models, OpenCode and slim-workers session

Branch `tui-run-models-session-hint`, merged into `main` at the end. Most code was
written by handoff workers (vibe deepseek-v4-1-flash) from briefs in `.handoff/*.md`,
reviewed and recorded with `handoff mark`; a short glm-flash trial (`zai-glm-5-3-flash`)
was ended the same day: it passed ~40% and twice stopped with nothing written.

**Built**

- **Run tab in columns, Models tab** (replaces Benchmarks): briefs, suites, tools
  (the review run) and past runs as fold-down lists; per-model passes with a Wilson
  range (`86% (69–95)`), cost per success (failed attempts included), why runs fail,
  review verdicts, weekly history, per-category picks (`MIN_RUNS=3`) and one-key
  routing (`routing.<category>` in config; `resolve_worker` reads the brief's
  `Category:` line, default `general`).
- **usage.csv** gained `category` and `stop` (`passed`, `failed_check`,
  `turn_limit`, `timeout`, `quota_limit`, `error`). Older rows were backfilled from
  their `last-run.json` (backup: `.handoff/usage.csv.bak-before-stop-backfill`).
- **`handoff mark <branch> clean|fixed|rejected [note]`** → `.handoff/marks.csv`;
  `handoff-report --json` joins it (newest per branch) as `marks`.
- **Session hint**: plugin `SessionStart` hook (`bin/handoff-session-hint`) tells
  Claude to plan and delegate, and offers `handoff init --yes` in a repo without
  `.handoff.json`; `session.hint` (user config) toggles it, shown as a green/red
  banner under the TUI header, `h` on the Overview.
- **Quota**: copilot read from `api.github.com/copilot_internal/user`; a throttled
  probe keeps the last reading; probes trusted 5 min. Boot fix: `--cached` shows any
  cached entry whatever its ttl, a local refresh keeps the last live reading, and
  each writer uses its own temp file (two racing writers had torn
  `~/.cache/handoff/quota.json`, after which nothing was ever cached again).
- **Overview running section**: brief title, live steps and tokens (vibe: summed
  from `vibe-out/session/journal/*.jsonl` `action_result` usage — equal to the
  final total), run count; the Overview reloads every 5 s while runs go, 15 s idle.
- **Known models**: claude, codex, copilot have no listing command, so
  `adapter_known_models` offers a built-in list (codex reads
  `~/.codex/models_cache.json`), shown as "built in, may be out of date" with the
  ids box kept. The line wizard (`handoff init`) still asks for typed ids.
- **OpenCode** (`docs/opencode.md`, `docs/opencodeusage.md`):
  - a free-limit run exits 0 but streams `{"type":"error","error":{"type":
    "provider.free-limit","status":429,"retryAfterMs":…}}` → now status ERROR,
    stop `quota_limit` ("hit the free quota"), not a resumable cap.
  - free quota estimate from `~/.local/share/opencode/opencode.db` (read-only;
    counts and times only): one shared "free models (estimated)" window, used =
    opencode-provider assistant turns since 00:15 UTC, limit = median turns before
    past free-limit hits (this machine: 54/199/206/271 — not a fixed number),
    reset from `retryAfterMs` (always 00:15:29 UTC). Local hook, so no live mode
    needed.
  - turn cap: `run` has no step flag, but with `--standalone` it reads
    `OPENCODE_CONFIG_CONTENT`; an agent `handoff` there has `steps: --max-turns`
    and denies webfetch/websearch/task; `OPENCODE_DISABLE_CLAUDE_CODE=1` keeps
    `~/.claude` out. ARGS now starts with `NAME=value` entries (run behind `env`).
- **Slim workers** (`workers.<name>.slim`, like vibe's), measured on
  an early bugfix fixture (since retired), 2 runs before/after, all passing:
  - codex −58% (~58.8K → ~24.7K tokens a run; 13.4K → 6.0K fixed input per
    request): `--disable` 12 unused features, `web_search="disabled"`,
    `project_doc_max_bytes=0`, `model_instructions_file` = `vibe-system.md`.
  - copilot −51% (63–81K → 31–39K input for the same 4–5 steps):
    `--excluded-tools` (15 tools), `--disable-builtin-mcps`,
    `--no-custom-instructions`. Copilot's quota counts premium requests, so the
    gain is speed.
  - opencode (agent `prompt: {file:vibe-system.md}`) and agy
    (`--disable-slash-commands`): built, off, **unmeasured**.
- **Codex was broken**: every run failed with "Invalid schema … additionalProperties
  … must be false when strict is true". The adapter now writes a strict copy of
  `share/report.schema.json` (closed objects, all properties required, optional
  ones nullable) to `$RUN_DIR/codex.schema.json`.
- **Copilot tokens**: the adapter finds copilot's own
  `~/.copilot/session-state/<id>/events.jsonl` whose `session.start` cwd is the
  worktree and records usage from the last `session.shutdown`, steps from
  `assistant.turn_start`, and the session id. Tested on a fixture only.

**Not verified / open**

- The opencode step cap and slim prompt in a real run; the candidate benchmarks
  (hy4-flash, mimo-v2.6-flash, then nemotron-3.5-super-vl, deepseek-v4.1-flash-free
  vs deepseek 1017). `.handoff/slim/after-reset.sh` does all of it after 00:15 UTC
  (~160 of ~200 shared free turns); the user cancelled it to save usage.
- agy: account quota exhausted until ~2026-12-08; its slim flag is unmeasured.
- Copilot token parsing against a real session; codex once hung for the full
  timeout while a second codex run was going — run codex one at a time.
- Your codex config names models by display name (`GPT-6-Luna`); codex's own id is
  `gpt-6-luna`.
- `docs/savingsnext.md`'s worker registry is still not built; OmniRoute
  (`docs/opencode.md` §4, `docs/omniroute.md`) not started.

**Tests**: 361 pass, 0 fail (full suite, fake CLIs). New files 450–469.
