# Running a handoff

[← back to the README](../README.md)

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
- `--sandbox` (require the bubblewrap sandbox; agy also gets its own
  `--sandbox`), `--no-sandbox` (run without it), `--dirty-ok` (accepted and
  ignored; a run no longer needs a clean tree)
- `--json` — one JSON object instead of the prose report

In a repo whose `origin` is not yours, handoff asks before it uses the repo's
`.handoff.json` (see the README's safety model). `handoff trust` keeps the file
as it is now; `HANDOFF_REPO_CONFIG=trust` or `=ignore` decides one run.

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

## Merge

`handoff merge <branch> [--mark clean|fixed [note...]] [--force]` lands a run's
work in the tree you are standing in: it applies the diff, copies the files git
does not track yet, and re-runs the acceptance the run recorded. Nothing is
committed. A run that failed its acceptance is refused unless you pass `--force`,
and so is one whose worktree changed a forbidden path: merge checks the worktree
against `.handoff.json` itself rather than trusting the recorded verdict, and a
run that broke a guard never records a PASS.

After the one `merged ...` line it prints which test files mention the files the
merge touched, so you can run those instead of the whole suite:

```text
merged handoff/x: 2 file(s) +20 -1, 1 new, acceptance PASS, marked clean
tests that mention these files: test/cases/080-wizard.sh test/cases/451-session-hint.sh
```

It only looks the names up under `test/` and `tests/` (never `test/benchmarks`),
leaves out tests the merge itself changed, shows at most 15 (`# +N more` after
that), and prints nothing when none match. It runs and skips nothing: a file name
that no test mentions can still be covered, so the list is where to start.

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

## Triage

When a test fails, `handoff triage` hands its log to one cheap worker instead of
having you or Claude read it. It keeps the last 80 lines, lists up to three repo
files those lines name as the worker's reading list, and asks for the likely
cause and the smallest fix. The worker edits nothing; the acceptance command is
the same clean-tree check a review uses.

```bash
test/run.sh test/cases/x.sh 2>&1 | handoff triage -     # a log on stdin
handoff triage failing.log [--worker a]                 # or a log file
handoff triage failing.log --dry-run                    # the brief and worker; nothing spent
```

It prints `cause <file>:<line>  <claim>` and `fix <one line>`. The worker is
`--worker`, else `default_worker`. The brief is kept in
`.handoff/triage/<id>/brief.md` and the report in `run.json` beside it. The
answer is a claim to check, not a patch: you decide what to do with it.

## Exit codes

| Code | Meaning |
| --- | --- |
| 0 | ok |
| 1 | acceptance failed |
| 2 | worker failed or did not report `done` |
| 3 | brief, config or setup problem |
| 4 | a forbidden path was touched; undo it, never accept it |

A benchmark sweep returns the worst code among its samples, so `0` means every
combination passed (see [Benchmark](benchmark.md#benchmark)).
