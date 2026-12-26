---
name: handoff-brief
description: How to write a handoff brief and run a cheap worker model (Vibe, agy, Copilot, OpenCode, Codex) so it finishes in few steps and few tokens. Use before writing any .handoff/*.md brief, choosing a worker or model, or running `handoff`, and when a run spent far more tokens than the change was worth.
---

# Writing a brief that a cheap model finishes cheaply

A handoff is worth doing only when the worker spends less than Claude would
have. The cost of a worker run is

    tokens ≈ steps × context per step

because a CLI agent re-sends its whole conversation on every step (every tool
call). The provider bills the repeat as cache reads. Context per step is the
CLI's own system prompt and tool list (about 8.5K tokens for Vibe, the same
for your own sessions as for a handoff), plus every file the worker has read
and every command output it has seen, kept for the rest of the run. So cut
steps first, then what each step carries.

Tests are covered by the `handoff-tests` skill. A brief's acceptance depends
on them being shaped that way.

## Is it a handoff at all?

Hand off only work you could describe completely in under 30 lines, with a
command that proves it worked. Do it yourself when:

- **the design is open.** If the brief lists rules for the worker to reconcile
  (precedence, edge cases, naming, what to show when data is missing), that is
  design. Settle it first. Then either do it yourself or write the behaviour
  out as input → output.
- **the brief would be longer than the change.**
- **the path is protected** (sync, merging, deletes, pairing, keys, TLS,
  login, or whatever `.handoff.json` forbids).

## Finding `Where to look:`: graphify first

Scouting is where a brief's tokens go, and graphify has already read the repo.
When `graphify-out/graph.json` exists (the session digest mentions it, or
`ls graphify-out`), query it before opening or grepping source:

    graphify query "<what the change touches>" --budget 1500
    graphify explain "<function>"        # what it connects to
    graphify path "<A>" "<B>"            # how two things link

Each hit prints `src=<file> loc=L<line>`. Take the file and line, read only
that function (a ranged Read), and put them on `Where to look:`. A query
returns related functions, not one answer: check the hit with a ranged read
before you trust it. No graph: one targeted grep is fine, but do not build a
graph in this session. Docs extraction run from a Claude session spends Claude
tokens; ask the user to run `graphify extract . --backend gemini` (their Gemini
key) or `graphify update .` (code only, offline, no key). After merging a brief
that adds or moves functions, `graphify update .` refreshes it for free.

## The shape

```markdown
# Task: <one line>
Scope: <files>
Category: <kind of work: ui, tests, refactor, docs, bugfix, data, …>
Read only: <whole files the worker may open, small ones only>
Where to look: <function names and line ranges, in prose>
Requires: <commands it needs>        (optional)
Do not touch: anything outside Scope. Do not commit.

<what to change, as decisions, not questions>

Acceptance: `<one command: a syntax check && the new test file>`
Report: files changed, tests run, uncertainties. Do not commit.
```

## Rules, each one paid for

1. **One mechanical change per brief.** One or two files plus one new test
   file. Batching is right only for edits of the same kind that need the same
   reading (restyling three screens against one design file). Never batch
   unrelated features to save a launch.
2. **`Read only:` holds whole, small files.** Never list a file over about 400
   lines: point at the function on the `Where to look:` line, or paste it (rule
   3). Parenthetical notes on `Read only:` are counted as extra entries by the
   preflight lint, so line hints go on their own line.
3. **Paste what it needs instead of naming it.** The 20–40 lines a worker
   must imitate or change, pasted into the brief, cost nothing extra per step.
   The same lines read from a 900-line file cost the whole file on every later
   step.
4. **Decisions, not questions.** Give the exact JSON shape, the exact printed
   line, and the exact name of every new function, key and field. Each guess
   the worker makes about format is a likely revision round.
5. **`Acceptance:` runs only the new tests**: `bash -n f.sh && test/run.sh
   test/cases/NNN-x.sh`, or `pytest tests/test_x.py`. Never end it with
   `>/dev/null 2>&1`: a failed run's report shows the failing lines of that
   output, and silenced output leaves it empty (batch 2, 2026-12-03). Never the full suite: it
   is slow, its output is large, and a worker that sees an unrelated failure
   starts debugging it. At merge, run the new files plus the existing files
   that cover what the diff touched; the full suite is CI's job after a push
   (`handoff-tests`, rule 11).
6. **Dry-run the acceptance command before spending a worker.** Run it on the
   base commit, in the worker's environment, and confirm it fails or passes
   cleanly. The environment in `handoff`'s case:
   `env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=<handoff>/share/hooks <cmd>`.
   A suite that cannot pass there will eat the whole turn budget.
7. **Check the plan too:** `handoff <brief> --dry-run` costs nothing, and its
   preflight line must say `0 warning(s)`.
8. **Always write `Category:`.** Use one of the shipped benchmark
   categories (`handoff benchmark suites` lists them: api, architecture,
   bugfix, data, database, devops, docs, orchestration, performance, refactor,
   research, review, security, shell, tests, ui, vision). Each run is
   recorded under its category, which is how the Models tab learns which model is
   good at which kind of work, and how `routing.<category>` picks a worker. A brief without
   one counts as `general` and teaches nothing.
9. **Write briefs with a quoted heredoc** (`<<'EOF'`) or the Write tool. An
   unquoted heredoc silently runs everything in backticks, which deletes the
   Acceptance command.

## Running it

- **Keep the brakes.** Use the configured turn cap (12–20 is plenty for a
  brief shaped like this) and the configured timeout. Add `--effort low` for
  mechanical work. Do **not** add `--continue-rounds`: a resumed Vibe round
  gets a fresh `--max-turns` on top of the first (20 + 40 = 60 steps in one
  run).
- **One run at a time until one has passed.** The first run tests the brief,
  the tests and the environment together. Four parallel runs multiply every
  mistake by four. Parallelism is for briefs already proven, on files that do
  not overlap.
- **Pick the model for the work.**
  - Vibe `deepseek-v4-1-flash-1017` (the default): strong one-shot, weaker
    over long sessions. Use it for short, fully specified briefs.
  - `--model zai-glm-5-3`: logic-heavy work, but it explores more. On
    2026-12-04 it hit the 20-turn cap on 2 of its 3 large multi-file briefs
    (397K and 375K tokens), while deepseek finished all six of its own,
    including a 333-line jq feature in 16 steps, plus all three of its next
    batch (6, 18 and 19 steps: a review fixture, two benchmark fixtures, and
    a TUI action touching two views). Prefer deepseek with a tighter brief.
    Use glm for one hard function, not for a multi-file feature.
  - `--model zai-glm-5-3-flash` (2026-12-04): 14 steps, 262K tokens for a
    two-file shell change with a new 115-line test. Cheap enough to use as the
    probe for an unproven brief. It wrote the happy path and left the failure
    path wrong (a concurrent sweep's exit code lost to `set -e`, so a failing
    sample reported a pass), so review its diff as if it had not been tested.
  - **A brief over about four files does not fit a cheap model at all**: the
    same day, deepseek hit the 20-turn cap on a five-file TUI feature at 897K
    tokens with the tests unwritten. Split by file set and by stage instead.
  - Mistral-hosted models cost $0 in money, so Vibe's `--max-price` never
    fires. Turns and time are the only brakes, and the quota is what you
    actually spend.
- **A turn-limit stop is a signal, not a retry.** Read the diff and the stop
  reason. The brief was too broad or the environment was broken. Finish it
  yourself or re-scope it; never resume blindly.
- **Measure every run.** Check the `steps` and `cache_read_tokens` columns in
  `.handoff/usage.csv`. A small change should take under about 20 steps and
  500K cache reads. More means the brief or the repo is the problem, not the
  model.

## Reviewing what comes back

Trust the diff and the exit code, never the worker's summary. Re-run
acceptance yourself, then look for chained EXIT traps, stages labelled after
they finish, tests that only assert what the code already does, and anything
outside Scope. Two runs on 2026-12-03 needed fixes of exactly this kind after
reporting success.

When acceptance fails, suspect the brief before the worker. Every rule you
state as fact ("every adapter sets a provider") is a test the worker will
write. Check it against the code before you send it: opencode leaves its
provider empty on purpose, so the worker's test was right and the brief was
wrong.

### Offer a review for a risky diff

For a risky, wide or unusual change, `handoff review <branch>` is an option to
offer the user — never a step to take on your own. A review sends the diff to
up to three workers and never edits anything; its findings are claims to check
against the code, not accepted conclusions. `handoff review show` and
`handoff review stats` are how the record is read.

## Evidence (handoff repo, 2026-12-03)

| run | steps | tokens | cause |
| --- | --- | --- | --- |
| 26-line report change | 25 | 697K (638K cache) | read a 3,700-line test file; acceptance suite could not pass in the worker's environment |
| price estimate | 60 | 4.9M (4.7M cache) | open design questions in the brief, the same test file, a continue round with 40 more turns |
| styli restyle, 2026-12-01 | 48 | 130K | one 15 KB file re-read across many small edits; three runs used a week's quota |
