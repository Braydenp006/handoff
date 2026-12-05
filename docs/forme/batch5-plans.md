# Batch 5 plans: benchmark presets in the TUI, and samples in parallel

Written 2026-12-04, after batch 4d merged. Every decision is made here so a
brief has nothing left to guess.

The goal, in the user's words: the shipped benchmarks should be presets in the
TUI that anyone can run to see whether the models they use are good at a task,
compared with the numbers we measured; there should be a button that runs them,
a way to choose the model and the provider, the results shown underneath, and
more than one benchmark running at the same time.

---

## 1. `--jobs N` in the core (one brief, the small one)

A suite runs its benchmarks one after another, which is 24 samples in series
for `--suite all --repeat 3`. The core gains concurrency; the TUI never
invents it.

- `handoff benchmark --suite <category|all> [--jobs N]`, N a whole number
  1..8, default 1. Anything else exits 3 with
  `error: --jobs takes a whole number 1..8`.
- **jobs 1 keeps today's behaviour and output byte for byte.** That is the
  path every existing test asserts.
- **jobs > 1:** the per-fixture preparation (copy the fixture, `git init`,
  commit, write the config and the brief) stays exactly as it is, one fixture
  at a time. Only the sweep is concurrent: at most N sweeps at once, each in
  its own subshell with its own cwd, writing to `$dest/run.log` and its exit
  code to `$dest/rc`. Printing happens after all of them finish, in the order
  the fixtures were matched (`data/tiny` before `shell/tiny`, sorted as
  today), so the output never interleaves and two runs of the same suite are
  comparable. Each block is the benchmark's name, its `run.log` indented two
  spaces, then `handoff benchmark show` from that fixture's repo.
- **Exit code:** unchanged precedence — 4 if any sample touched a forbidden
  path, 2 for a worker or setup failure, 1 for produced work that failed
  acceptance, 0 when all passed; the worst of the samples wins.
- **`--dry-run`** gains `  jobs: N` after the run-count line, and the JSON
  gains `"jobs": N`, so the confirmation screen can show it.
- No `wait -n`: macOS ships bash 3.2, which has none. Poll the pids with
  `kill -0`, or wait the current batch out.

Test `396-suite-jobs.sh`: two fixtures in one `HANDOFF_SUITES_DIR`
(`data/tiny`, `shell/tiny`), one fake worker, `--repeat 1`. `--jobs 1` and
`--jobs 2` must both print `data/tiny` before `shell/tiny`, each exactly once;
`--jobs 2` leaves a `run.log` per fixture; `--jobs 0` exits 3 with the
message; `--dry-run --jobs 3` prints `jobs: 3`.

## 2. Presets in the Benchmarks tab (two briefs, TUI)

### What a preset is

The shipped categories are the presets: `all`, then one row per category the
core reports (`handoff benchmark suites --json`), each with its benchmark
count. They are the tab's rows, above the repo's own sweeps, so the tab opens
on them and the list is the thing you act on. No separate picker screen for
which suite: that list *was* the `s` screen, and it moves into the tab.

A row reads:

    ▸ all      8 benchmarks   last: 3/3 passed
      data     1 benchmark

`last:` comes from the newest suite run of that preset in
`$XDG_STATE_HOME/handoff/suites/` (`suite.json` per run: `benchmarks`,
`started_at`, `finished_at`), and is omitted when there is none. The count
comes from `suites --json`, never from a directory listing of our own.

### The model and provider choice

`handoff models --json` already carries, per worker: `name`, `provider`,
`installed`, the configured `model`, and the ids the worker can list. So the
picker rows are `worker:model` pairs, cap the listed models per worker at 8
plus a `default` row, and skip claude (it is the reviewer, not a baseline) and
anything not installed or not enabled. A row reads `vibe:deepseek-v4-1-flash-1017
mistral` — worker, model, provider, because the provider is what the user
asked to choose and it is not derivable from the worker name by eye.

### Brief 2a (single pair, one run)

- Tab rows: presets then sweeps; `↑/↓` or `j/k` move over both; `enter` on a
  preset opens the picker, `enter` on a sweep keeps today's detail.
- Picker: `j/k` move, `enter` chooses, `esc` cancels. Choosing a pair opens
  the confirmation showing the exact argv
  `handoff benchmark --suite <preset> --workers <w> --models <m> --jobs 3` and
  the core's own `--dry-run` lines; `y` runs it, `n`/`esc` cancels. Nothing is
  spent before `y`, same as every other action.
- When it finishes, the tab keeps the preset row **and** prints the suite's
  own table under the list, so the numbers sit next to the choice that made
  them: the tail of the run's log, which is the core's aggregate per
  benchmark, plus `handoff benchmark show <suite-id>` output when the core
  reported one. `esc` clears it.
- Test `440-tui-bench-presets.sh`, copying `420-tui-suites.sh`: the tab shows
  `all` and `data` with counts, `enter` opens a picker containing `vibe`,
  `enter` shows `handoff benchmark --suite`, `n` cancels and leaves no
  `suites/` dir. It updates `420-tui-suites.sh` if `s` no longer exists.

### Brief 2b (several pairs at once)

- `space` marks rows in the picker, up to 3. `enter` on a marked set starts
  **one core process per pair**, in parallel, each its own run object, each
  its own argv (`--workers w --models m`) — the core stays the only thing
  that runs a sample, and per-pair models stay per-pair instead of becoming a
  cross product.
- The tab shows one result block per pair as each finishes, labelled with the
  pair, in the order the pairs were chosen. `x` stops all of them, `esc`
  leaves the blocks.
- Test `441-tui-bench-multi.sh`: with the fake worker, two marked rows start
  two runs (two `handoff benchmark --suite` lines, both `--jobs 3`), and the
  screen shows both pairs' blocks when they end.

### Order

`--jobs` (brief 1) is independent of the TUI files and is the probe for
zai-glm-5-3-flash. 2a then 2b, in that order, because 2b marks rows 2a draws.

---

## Status, 2026-12-04

- **1 (`--jobs`)** merged. zai-glm-5-3-flash wrote it in 14 steps / 262K
  tokens; the review found that `set -e` in the background subshell lost a
  failing sweep's exit code, so every failing sample read as a pass under
  `--jobs > 1`. Fixed, and test 396 now has a fixture that fails its check.
- **2a (presets, picker, results)** merged. deepseek wrote most of it in 20
  steps / 897K and hit the turn cap before the test; the review finished the
  load path (the model listing is no longer part of the tab's load — it asks
  every installed CLI and stalled the first draw), the picker rows (built from
  `status`, ids added from `handoff models` when it answers), test 440 and
  420's extra key.
- **2b (several pairs at once)** not started. `space` marks picker rows, one
  core process per pair, one result block per pair.
- **2b (several pairs at once)** merged, 2026-12-04, deepseek in 25 steps / 1.1M
  tokens with acceptance green; the review re-wrapped the confirmation line and
  isolated one test. `space` marks up to three picker rows, `enter` plans one
  sweep per marked pair in the order marked, `y` starts one core process per
  pair, `x` arms then terminates all of them, and the finished tab draws one
  `1/2` `2/2` block per pair. Building it turned up four things worth recording:
  - **A preset's results never drew.** `bench["stage"]` never reached `done`, so
    `bench_results` was dead code and test 440 passed on the footer message
    ("the results are under the list") rather than on a block. Test 440 now has
    the block to prove it.
  - **The picker hid every model**: eight ids per worker and a 34-character cut,
    so `opencode:mistral/zai-glm-5-3-flash` was behind
    `opencode:mistral/ministral-14b-lat…`. It is an accordion now: one head row
    per worker (`+N` folded, `-N` open), `l`/`→` opens, `h`/`←` folds, the window
    follows the cursor, and a 43-character id shows whole. Test 445.
  - **It read the wrong key.** `model_rows` looked for `model` where `status`
    carries `default_model`, so every worker read as `default` even when it was
    configured with a real id — the bug that made the accordion heads look empty.
  - **One slow CLI cost every worker its ids.** The listing is one command with
    a 15s cap, and on this machine `opencode models` under a throwaway
    `XDG_CONFIG_HOME` takes 20s, so the picker silently drew no ids at all. It
    now says `ids not listed: models --json timed out after 15s · u retries`.
- **The review was built and undocumented.** `handoff review <branch>`,
  `show`/`mark`/`stats` and History's `v` appeared in no README, no
  `commands/handoff.md` and no skill, which is why "run the checkers" had no
  answer from the docs. README `## Review`, a command-doc section and a
  `handoff-brief` subsection now cover it; glm-flash wrote them in 7 steps.
- Still open: the cross-model verdict. The suite table still shows claude as the
  baseline and `n/a · <reason>` where nothing was measured, because a real
  verdict wants `handoff recommend` reading suite results — and that needs the
  real-quota suite run, not a fake worker.
- **The benchmark set grew to 16 categories / 28 fixtures** from a second
  session, verified here rather than re-run wholesale: `test/cases/400` is 28/28,
  no checker touches the network or installs anything, the three `vision`
  fixtures carry real images, and the hard ones test behaviour (four injection
  payloads plus LIKE escapes and a schema sha; a reference implementation plus a
  5s budget for 150k values). Committed. Eleven of the new briefs exceed the
  30-line preflight warning; left as written, since shortening them shortens the
  task (`docs/recommendations-and-suites.md` has the note).
- **Fixed while integrating:** `--dump benchmarks` raised ValueError since 2a
  (bench_fetch grew `suites`), which silently aborted the whole suite at
  `110-benchmark.sh`; suite ids were second-granular, so two pair processes
  started together corrupted each other's state (`suite-…-<pid>` now); and
  440/441 read preset rows and counts as literals, so every new shipped category
  broke them (both derive from the dump now).

## Session notes: the picker, the briefs index, and the checker (this turn)

- **The checker the user asked for exists now.** `handoff benchmark validate
  [<category>|<category/name>|all>] [--json]` copies a fixture's `repo/`, commits
  it, runs `check.sh` (must fail), applies `solution.patch`, runs `check.sh`
  again (must pass). No worker, no quota; exit 1 if any fixture is broken, 3 if
  the name matched nothing. It is the same rule `400-benchmark-suites.sh`
  enforces, now available at the CLI and from the Run tab (`v`).
- **One list for both kinds.** `handoff briefs [--json]` returns
  `{briefs: [...]}`: `kind: benchmark` rows (`id`, `category`, `name`,
  `difficulty`, `brief`, `check`, `repo`, `command`, `needs`, `why`) and
  `kind: tool` rows (`review`, `handoff review <branch>`, "a branch with a
  diff"). The Run tab reads the same call, so the section cannot drift from the
  CLI, and a new fixture appears in both without a second edit.
- **`benchmark try <category/name>`** runs exactly one shipped fixture through
  the ordinary run path (one sample unless `--repeat`). `bench_suite_run` now
  accepts an id as well as a category; a typo exits 3 with `try: handoff briefs`.
- **Run tab:** the `default briefs` section under the repo's own brief list.
  `J`/`K` move in it and give it the cursor, `j`/`k` go back to `.handoff/`,
  `enter` opens the ordinary confirm screen (nothing spends before `y`), `v`
  validates the highlighted fixture's check. A tool row prints its command and
  what it needs instead of starting a run that would fail without a branch.
  `r` reloads the shipped list with status.
- **Tests:** new `test/cases/449-short-briefs.sh` (5 checks: index shape vs disk,
  `validate` ok/exit-3, `try --dry-run` is one run, and the section + keys at the
  python level). Green with `160`, `110`, `395`, `400`, `120`, `100`, `446`,
  `447`. Two `set -e` traps worth remembering: `cmd; rc=$?` never runs `rc=$?`
  when `cmd` fails (use `cmd && rc=0 || rc=$?`), and a subshell that fails on
  purpose needs `|| rc=$?` or the whole core exits mid-loop.
- **Claude labels, for the record:** claude ships no listing command (`claude
  models` is a prompt), so handoff cannot list it. `claude --help` names the
  aliases `fable`, `opus`, `sonnet` (`haiku` also resolves); the bundle carries
  ids like `claude-opus-5-5`, `claude-sonnet-5`, `claude-haiku-5-5`,
  `claude-fable-5-2` and older `claude-{opus,sonnet,haiku}-4-*`. The two pinned
  rows in `share/model-presets.json` make `sonnet` and `opus` one keystroke away;
  `workers.claude.models` lists the ones the pickers offer.
