# Tests and briefs that a worker finishes cheaply

Read this before writing a brief, and when setting up a repo that will take
handoffs. Every rule below comes from a run that paid for breaking it.

## Where a worker's tokens go

A worker re-sends its whole conversation on every step (every tool call). The
provider bills that as cache reads, so:

    cost ≈ steps × context per step

Context per step = the CLI's own system prompt and tool list (about 8.5K tokens
for vibe, fixed) + every file it has read + every command output it has seen.
Once a large file is read, it is paid for again on every later step.

Two runs from 2026-12-03 on this repo show the scale:

| run | steps | total tokens | what drove it |
| --- | --- | --- | --- |
| token tally, 26-line change | 25 | 697K (638K cache) | read a 3,700-line test file; debugged a suite that could not pass in its environment |
| price estimate, design work | 60 (hit the cap twice) | 4.9M (4.7M cache) | an unsettled design, the same test file, the same broken suite, a resume round with 40 more turns |

So cut **steps** first, then **context per step**.

## How a repo's tests should be built

1. **One test file per feature or batch**, not one long script. A worker opens
   only the file it adds to (about 100 lines), never a 3,000-line suite. A
   shared helper file (`test/lib.sh`, `conftest.py`) holds the fixtures, and
   every test file sources it. This repo is the example: `test/lib.sh`,
   `test/cases/NNN-name.sh`, and `test/run.sh [file…]`. A fixture that two
   files need goes in `lib.sh`, never in one of the two files.
2. **Every file can run on its own**: `bash test/savings.sh`,
   `pytest tests/test_savings.py`. That command is the brief's `Acceptance:`.
   The full suite is the reviewer's check at merge time, which costs no model
   tokens.
3. **Hermetic, and immune to the worker's environment.** A worker runs with
   `GIT_CONFIG_COUNT/KEY_0/VALUE_0` pointing `core.hooksPath` at hooks that
   refuse every commit. A suite that builds throwaway git repos must
   `unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0` first.
   Otherwise every test fails inside the worker, and the worker spends its turns
   debugging your harness. Also redirect `HOME`/`XDG_*`, use fake CLIs on
   `PATH`, and make no network calls.
4. **Quiet on success, specific on failure.** Print one `ok   <name>` line per
   case. On failure, print the case name, the exit code and the relevant
   output, indented. Never dump the whole log. Whatever a test prints, the
   worker reads, and it stays in its context.
5. **Fast.** An acceptance command that takes more than about a minute invites
   the worker to start investigating instead of waiting. Keep the per-file run
   in seconds.
6. **Check a dry run before you hand off.** Run the brief's `Acceptance:` once
   yourself on the base commit, under the worker's environment
   (`env GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=<repo>/share/hooks <cmd>`).
   If it cannot pass or fail cleanly there, fix that before spending a worker
   on it.
7. **Show the pattern to copy.** Keep one short, idiomatic test per kind
   (a JSON contract, a TUI `--dump`, a CLI exit code) that a brief can name as
   "imitate this".

## How a brief should be written

- **Settle the design first.** The brief says *what to write*, never *what to
  decide*. If it lists rules the worker must reconcile (precedence, edge cases,
  naming), that is design work. Do it yourself, or write the exact behaviour
  out as a table of input → output.
- **One mechanical change per brief**, ideally one or two files plus one new
  test file. Run two small briefs rather than one broad one.
- **`Read only:` names whole files, and only small ones.** Put line hints on a
  separate `Where to look:` line (parenthetical text on `Read only:` is counted
  as extra entries). Never list a file over about 400 lines. Point at the
  function instead, or split the file first.
- **`Acceptance:` runs the new test file only**, plus a syntax check
  (`bash -n`, `py_compile`). Never the full suite.
- **Ask for whole-file writes** when a file changes in many places.
- **Give exact expected output** where it matters: the JSON shape, the printed
  line. Guessing at format costs extra rounds.

## How to run it

- **Keep the default brakes**: `max_turns` 20, no `--continue-rounds`, the
  configured `--timeout`. Add `--effort low` for mechanical work. A resume round
  can more than double the spend: it ran with `--max-turns 40`.
- **One brief to completion before any parallel runs.** The first run tests
  the brief, the tests and the environment. Running four in parallel
  multiplies every mistake by four.
- **A turn-limit stop is a signal, not a retry.** Read the diff and the stop
  reason. Re-scope or finish the work yourself, and never resume blindly.
- **After the run**, check `cache_read_tokens` and `steps` in
  `.handoff/usage.csv`. Over about 20 steps or 500K cache reads for a small
  change means the brief or the repo is the problem, not the model.
