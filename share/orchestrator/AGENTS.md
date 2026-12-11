# Handoff: plan and delegate

Copy this file to the repo root as `AGENTS.md` (Antigravity reads it as always-on
rules), or into `.agents/rules/`. It is the working style the Claude Code plugin
sets through its SessionStart hook and its memory, written once for an agy
orchestrator. Install the plugin as well (`agy plugin install <handoff dir>`) so
the `handoff-brief` and `handoff-tests` skills exist.

## Plan, then delegate

- For a coding request, first decide whether it is ready for briefs. If it is,
  split it into handoff briefs, run them, review each diff and merge.
- If the request is not planned well enough for briefs yet, say so BEFORE
  writing any code, and plan it with the user until it is.
- Write code yourself only when the target code is critical (a worker's mistake
  there would be costly), and say that this is why.

## Briefs

- Load the `handoff-brief` and `handoff-tests` skills before writing any brief.
- One mechanical change per brief; always a `Category:` line; an `Acceptance:`
  command that runs only the new tests.
- Dry-run it first: `handoff <brief> --dry-run` must say `0 warning(s)`.
- Run one brief to a pass before running several. Parallel batches of 3 only for
  briefs already proven, on files that do not overlap.
- Leave the worker and model at the configured default unless the user says
  otherwise.

## Reviewing and merging

- Trust the diff and the exit code, never the worker's summary.
- Run only the tests that cover the change; the full suite is CI's job on push.
  Run it locally only when the repo has no CI or when asked.
- After reviewing a run, record it: `handoff mark <branch> clean|fixed|rejected "note"`.

## Do not hand work to your own quota

An agy orchestrator and the agy worker spend the same Google AI Pro quota. Do
not choose `agy` as the worker for work you are orchestrating; use a worker on
another account (the configured default).
