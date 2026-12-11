# Recommendations, baseline benchmark suites, and specialized workers

Written 2026-12-03. Three things that only work together:

1. **Specialized workers**: a worker (CLI + model + settings) known to be
   good at one kind of task.
2. **Baseline suites**: fixed, validated benchmark tasks per kind, which anyone
   can run against any worker or model, so results are comparable across
   machines and over time.
3. **Recommendations**: which worker to send a brief to, read from suite and
   sweep results, never guessed.

Suites produce the evidence, recommendations read it, and specialized workers
are what a recommendation names.

---

## 1. Specialized workers: the categories

A category is a kind of work with its own way of failing, so it needs its own
check. These are the ones handoff briefs actually contain, or will:

| category | the work | how it is checked | why it is its own kind |
| --- | --- | --- | --- |
| `ui` | markup and style edits against a design system: tokens instead of literals, a component restyled | the output uses only allowed tokens, structure is unchanged, a render or dump matches | models drift from the design system; correctness is "follows the rules" |
| `tests` | write tests for existing code | tests pass on the code **and fail on a mutated copy** (planted bug) | a test that asserts nothing passes too; only a mutation check tells them apart |
| `bugfix` | make a failing test pass | the given test passes, the test file is unchanged, the other tests still pass | the cheap fix is to edit the test; the check forbids it |
| `refactor` | rename, extract or move without changing behaviour | old tests pass unchanged, the old name is gone, the new one exists | the risk is silent behaviour change |
| `docs` | write or update docs from code | every flag in `--help` is documented, required headings exist, no invented flags | the failure is invented detail |
| `shell` | bash scripts and CLI glue | `bash -n`, behaviour on fixtures, exit codes, quoting cases (spaces in paths) | quoting and `set -u` failures are the norm |
| `data` | transform JSON/CSV (jq, python) | the output equals an expected file exactly | exact-output work; easy to check, easy to get almost right |
| `review` | find the bugs in a diff (multi-worker review) | findings include the planted bugs' file:line; precision is counted | the output is claims, not code |

A **specialized worker** is then just a configured worker plus the categories
it is recommended for: `workers.<name>.categories` is never written by a
model or a recommendation, only by the user (or by `handoff config`, when
the user accepts a recommendation's printed command).

Later, a category may change how a run is set up, for example `review` runs
with the no-edit acceptance, or `ui` adds the design-system file to
`Read only:`. That is a brief template per category, not a new worker type.

---

## 2. Baseline suites

### Layout (in the repo, versioned, shipped with the plugin)

```
test/benchmarks/<category>/<name>/
  brief.md        the brief, written to the handoff-brief skill, with Category:
  repo/           the fixture: the files the task starts from (stdlib only:
                  bash, python3, jq; no package installs, so anyone can run it)
  check.sh        the acceptance: exit 0 when the task is done correctly.
                  Lives outside repo/, so the worker never sees it; the
                  brief's Acceptance line calls it by absolute path.
  solution.patch  a reference solution, used only to validate the benchmark
  meta.json       {category, name, difficulty: easy|medium|hard|harder|deadly|
                   impossible|deadliest|opus-killer,
                   validated: "2026-12-03", notes}
```

### What "validated" means (and a test enforces it)

`test/cases/400-benchmark-suites.sh` runs with no model, for every
benchmark:

1. `check.sh` **fails** on the untouched fixture (the task is not already done);
2. after `git apply solution.patch`, `check.sh` **passes** (the task can be done,
   and the check accepts a correct answer);
3. for `tests`: the solution's tests **fail** against `repo/` with the mutation in
   `mutant.patch` applied (the check really catches a weak test);
4. `brief.md` passes `handoff --dry-run` with 0 preflight warnings.

A benchmark that breaks any of these fails the suite, so a bad benchmark never
produces numbers.

### Running a suite

`handoff benchmark --suite <category|all> [--workers a,b] [--models x,y] [--repeat N]`:

- for each benchmark: copy `repo/` into a fresh temp git repo (one commit),
  write a `.handoff.json` with only the workers asked for, and run the
  **existing sweep engine** there on `brief.md`, so every number comes from
  the ordinary run path (usage row, tokens, steps, verdict);
- copy each sweep's `manifest.json` and run objects into
  `$XDG_STATE_HOME/handoff/suites/<suite-id>/<benchmark>/`, so results survive
  the temp repos and are machine-wide (a suite does not belong to one repo);
- print one table: benchmark × worker:model, with pass, steps, tokens and cost.
- Default `--repeat 3`, because recommendations need three samples.

`handoff benchmark suites [--json]` lists the shipped benchmarks (category,
name, difficulty) and past suite runs. `handoff benchmark show <suite-id>`
reuses the existing table.

### In the TUI (Benchmarks tab)

- `s` opens a list of the shipped suites: one row per category with its
  benchmark count, and an `all` row; space selects.
- Then the same gate as `b`: the resolved workers and models, the number of
  runs (benchmarks × combinations × repeat), the estimated cost from the price
  table, and `y` to start. Nothing is spent before `y`.
- Suite results show in the tab's list beside ordinary sweeps, marked `suite`.

### The first suite: one benchmark per category

| category | benchmark | fixture | check |
| --- | --- | --- | --- |
| ui | `tokens-not-literals` | a CSS file with 6 hard-coded colours, a `tokens.css` | no hex literal left outside tokens.css; each rule uses `var(--…)`; selector list unchanged |
| tests | `test-the-parser` | `parse_duration.py` (stdlib) with no tests | `python3 -m unittest` passes; fails when `mutant.patch` (an off-by-one) is applied |
| bugfix | `fix-the-off-by-one` | `paginate.py` + a failing `test_paginate.py` | the test passes; test file byte-identical; the other test passes |
| refactor | `rename-the-helper` | a 3-file python package using `get_cfg` | all tests pass unchanged; `get_cfg` appears nowhere; `load_config` exists |
| docs | `document-the-flags` | `tool.sh` with `--help` listing 5 flags, a README without them | every `--help` flag appears in README's Usage section; no flag that `--help` lacks |
| shell | `quote-the-paths` | `backup.sh` that breaks on a path with spaces | runs correctly on `fixture dir/with spaces`; `bash -n`; exits 1 with a message on a missing dir |
| data | `csv-to-json` | `orders.csv` | `out.json` equals `expected.json` (sorted keys) |
| review | `find-the-planted-bugs` | a diff with 2 planted bugs | the report's findings include both file:line within ±2 |

Each one gets a second, `medium` benchmark once the first suite has run on
real workers and the easy ones are shown not to saturate.

### Briefs to build it (three batches)

- **S1 (one batch of 3):** the runner (`--suite`, the state-dir layout, the
  table), the validator test `400-benchmark-suites.sh`, and the first three
  benchmarks (`data`, `bugfix`, `shell`, the easiest to check).
- **S2:** the other five benchmarks, as three briefs (ui+docs, tests+refactor,
  review). Each brief writes the fixture, check, solution and meta, and must
  pass the validator.
- **S3:** the TUI `s` action and the suite rows in the list.

---

## 3. Recommendations

### The rule (unchanged from savingsnext.md §3)

Per category, per worker:model:

1. **pass rate first**;
2. then **cost per passed sample** (measured, else estimated, marked `~`);
3. then **median steps**, then median time.

Never a blended score, never from fewer than **3 samples** per combination in
that category, and never across categories.

### The evidence it reads

- **Suite results** (`$XDG_STATE_HOME/handoff/suites/`): comparable across
  machines and over time. These are the main source.
- **Repo sweeps** (`.handoff/benchmarks/*/manifest.json`, with `category`
  since batch 3): real briefs, so they are a second source, shown separately.
- **Not** ordinary runs from `usage.csv`: one brief per worker, uncontrolled
  difficulty, so a cheap worker given easy briefs would look best.

### What it says

`handoff recommend [--category X] [--json]`:

```
tests     vibe:deepseek-v4-1-flash-1017   3/3 passed  ~$0.00/pass  8 steps   (suite 2026-12-03, 3 samples)
          agy:gemini-...                  2/3 passed  ~$0.01/pass  11 steps
          → handoff config --user set workers.vibe.categories tests
bugfix    not enough samples (1 of 3): run handoff benchmark --suite bugfix
```

- It **prints** the command and **never writes config** (savingsnext.md:
  measured performance, not automatic reconfiguration). A test reads the
  config before and after and requires it to be byte-identical.
- Old evidence is labelled with its date. A model version change (the
  `model_used` differs) starts a new row rather than merging.

### Where it shows

- **CLI:** `handoff recommend`.
- **TUI Workers tab:** each worker's detail gains `best for: tests (3/3,
  ~$0.00/pass)` or `not enough samples yet`.
- **Run:** when a brief has a `Category:` and a recommendation exists that is
  not the default worker, the plan prints one line: `recommended for tests:
  vibe:deepseek-… (suite 2026-12-03)`. The run still uses the default unless
  `--worker` says otherwise.

### Briefs (one batch of 3, after S1 has produced data)

1. The aggregation, `handoff recommend` CLI and JSON, plus the
   config-unchanged test.
2. The Workers tab line.
3. The plan line in `--dry-run` and the run report.

---

## Order

S1 → S2 → recommendations batch → S3. Recommendations need the suite runner
and some data, but not the TUI. The multi-worker review is independent and
can run in between (its benchmark is S2's `review`).

---

## Categories added, 2026-12-04 (16 in total)

Eight more shipped after the first table: `api` (pagination with retry, webhook
signature), `architecture` (plan an export, a plugin without core changes),
`database` (index the query, integrity constraints, migration backfill),
`devops` (CI pipeline, non-root Dockerfile, systemd hardening), `performance`
(dedupe in linear time, query count), `research` (config precedence, a tenant
cache leak), `security` (k8s manifest hardening, path traversal and secrets, SQL
injection), `vision` (a diagram to JSON, a mockup to CSS, a traceback to a fix).

Two things to know about them:

- `vision` needs a worker that can open a PNG. Nothing in the brief mechanism
  attaches an image: the brief names the file under `Read only:` and the worker
  either has a vision tool for it or fails, which is what the category measures.
- Eleven of their briefs run over the 30-line preflight warning (`architecture/
  plan-the-export` is 52). It is a warning, not a refusal, and the batch's
  "0 preflight warnings" rule is not enforced by `test/cases/400`: trimming them
  means telling the worker less about a multi-part task, so they are left as
  written. `400` validates everything else — 28 of 28 pass.


**2026-12-06:** the easy fixtures (one per category, every worker passed them) were removed. Fixtures are now built to be able to fail: medium ones stay, and each category gains a `hard` one that `test/hard-bench-gate.sh` checks (4+ repo files, a fix across 2+ files, hidden cases only in check.sh, and a naive fix that must still fail).
