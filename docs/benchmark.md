# Report and benchmark

[← back to the README](../README.md)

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
handoff benchmark try database/migration-backfill --workers agy       # one sample of one fixture
handoff benchmark validate database/migration-backfill                # is its check honest?
handoff benchmark validate all                             # every fixture
handoff benchmark missing --workers vibe --models m        # fixtures m has fewer than 3 samples of
handoff benchmark --suite all --missing --workers vibe --models m   # run only those samples
```

`missing` counts every sample a worker:model left in an earlier sweep, pass or
fail, and lists each fixture short of `--min N` (default 3) with how many it
needs. `--suite … --missing` then runs just that difference: a fixture with 2 of
3 gets 1 more sample, a fixture it has never seen gets 3, and a second run spends
nothing. It takes one `--workers` and one `--models`. The counts come from the
sweeps kept under `~/.local/state/handoff/suites/`, so deleting those folders
makes the model look as if it had never run them. New fixtures show up as missing
for every model without any other change.

`handoff briefs` is one list of two kinds, and the difference matters: a
**benchmark** brings its own repo and a check that decides pass or fail from the
code alone, so two workers are comparable; a **tool** brief answers with findings
instead of code — today `handoff review <branch>`, which needs a branch with a
diff. The CLI and the management interface read the same call, so a fixture added
to `test/benchmarks/` appears in both.

A fixture's `brief.md` is written like the briefs people actually send (a few files, one
new test, one acceptance command, under 30 lines), because what a fixture costs in tokens
is meant to compare with a real run, and the table reports that per fixture. Medium and
hard fixtures can fail; there are no easy ones.

The **orchestration** fixtures compare orchestrators, not coders, and no second
model runs in any of them, so a sample costs what the orchestrator itself uses.
`split-the-feature` checks a plan, `review-the-runs` the verdicts on five finished
runs, and `run-the-workers` the whole job: its packed `worker.py` stands in for a cheap
worker, gives the same work for the same brief, and makes the mistakes real ones
make. The check runs that worker again on every brief, so the runs can't be made up.

Two tiers sit above hard, for workers that pass every hard fixture. A **harder**
fixture holds several related bugs across four or more files, under a written
contract that decides every edge case, and its check compares hundreds of random
inputs with an exact reference, so fixing the obvious bug is never enough. A
**deadly** fixture asks for a correct algorithm, not a fix: an exact answer on
cases a reference model or Python itself decides, plus a speed requirement the
start code cannot meet. Both kinds keep the same layout and the same brief size,
and `--difficulty harder,deadly` runs only them.

Two more sit above those, because a strong model passed every harder and deadly
fixture. An **impossible** fixture is a rewrite against a long written contract
with no outside oracle to compare against (a spreadsheet engine with exact
fractions, a Raft log under random crashes and partitions), checked against a
reference on thousands of random cases. A **deadliest** fixture is a SQL engine
in pure Python that must return exactly what SQLite 3.45 returns, value and type,
on 6,000 recorded random statements, and stay fast on 50,000-row tables; the
answers were recorded once with `reference/gen.py`, so the check does not depend
on the SQLite your Python links.

An **opus-killer** fixture goes further, because Opus passed the deadliest one
too: the same SQL engine from the same weak start, but its contract adds CTEs
(recursive ones included), subqueries in `FROM`, window functions with every
frame kind, `EXCLUDE` and named windows, `FILTER`, ordered `group_concat`,
`printf`, collations and `NULLS FIRST/LAST`. It is checked on 8,000 recorded
statements (`reference/gen2.py`) and 20 timed queries.

These tiers get more time. A fixture's worker timeout is raised to at least 20
minutes for harder, 45 for deadly and 60 for impossible, deadliest and
opus-killer, and its
acceptance check to at least 15 minutes. A longer limit the repo already sets is
kept, 0 (no limit) stays 0, and `--timeout` on the command line still wins.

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
agy against claude needs a price for the model, and `handoff prices` ([costs.md](costs.md#prices-and-the-money-you-read-them-in)) is
where you type one. The estimate itself — what claude *would* have cost, and a
running tally in money and claude tokens — is specified in
[`docs/forme/savingsnext.md`](forme/savingsnext.md), together with recommendations and
the marketplace. The Planned tab says the same in the app.

## How `handoff recommend` scores a model

For each category it picks the model with the best **weighted** pass rate. A pass
on a fixture counts what the fixture is worth (opus-killer 14, deadliest 12,
impossible 10, deadly 8,
harder 6, hard 4, medium 2, easy 1); a pass
on your own brief counts 8. A model needs 3 runs in the category before it can be
picked, and a category with only one such model is listed as `single` instead.

The rate is weighted passes divided by the weight of everything the category
holds, not only of what the model happened to run. A model that has run some of a
category's fixtures is held to the rest at 3 samples each, so passing every
medium fixture and never touching the hard one scores well under 100% (the pick
says `(3 fixture sample(s) not run)`). A model with no fixture runs in the
category, only real briefs, is compared on those alone. `m` on a model in the
Models tab lists what it has not run, and running that fills the gap.
