---
description: Hand a scoped, mechanical coding task to a cheaper worker model
argument-hint: [goal or task file]
disable-model-invocation: true
---

Hand execution to a cheaper worker: `agy` (Gemini Hydrogen), `vibe` (Mistral
Vibe), `copilot`, `opencode`, `codex` (OpenAI) or `claude` (Claude Code). Workers
are adapter files in `share/workers/`, so another CLI is another file, and
`share/workers/templates/` holds the skeleton plus provider presets for
OpenRouter, xAI/Grok and Meta/Llama models. Claude
keeps the plan, the brief and the review; the worker reads the repo, edits files
and runs tests.

The repo's `.handoff.json` defines the forbidden paths, the workers and their
models. The wrapper enforces it: a brief whose Scope names a forbidden path is
refused, and a run that touches one exits 4. Never edit `.handoff.json` to get a
task through.

On a repo that has no `.handoff.json`, run `handoff init` first, then add the
protected paths to `forbidden[]`. Run `handoff doctor` when a handoff fails
before it starts (it exits 1 and names the missing piece), or once after
switching worker CLIs or editing the config. Neither spends quota.

**Never hand off** work the repo marks as protected (sync, merging, deletes,
pairing, keys, TLS, login, or whatever `.handoff.json` forbids). **Do not
delegate an unsettled plan.** If the design or the approach is still open, stop
and plan first. A handoff is for work you can describe as a short brief with a
runnable acceptance check.

Task: $ARGUMENTS

If the task above is a file path, read it before writing the brief.

First check that the repo has a `.handoff.json` at its root. If it does not,
stop and ask the user to add one, starting from `examples/.handoff.json` in the
handoff repository. Do not invent policy or copy another repo's forbidden list.

## 1. Write the brief

Load the `handoff-brief` skill first (`skills/handoff-brief/SKILL.md` in the
handoff repository): it covers how to write the brief, choose the model and
run it so the worker finishes in few steps. Load `handoff-tests`
(`skills/handoff-tests/SKILL.md`) when the brief adds tests or the repo's
tests are not yet one file per feature. The short version: settle the design
yourself, give one mechanical change, keep `Read only:` to small files or paste
the lines instead, make `Acceptance:` run only the new test file, dry-run it in
the worker's environment, keep the default turn cap with no
`--continue-rounds`, and run one brief to completion before any in parallel.

Write `.handoff/task.md` with exactly this shape:

```markdown
# Task: <one line>
Scope: <files or packages>
Read only: <the files the worker may open>
Requires: <commands the worker needs>   (optional)
Do not touch: <files, behaviours, or "nothing else">
Acceptance: `<one shell command>`
Report: files changed, tests run, uncertainties. Do not commit.
```

Rules for the brief:

- `Acceptance:` must be one runnable shell command. Chain with `&&`, not prose.
  Example: `go test ./core/... && gofmt -l core/`
- Add `Requires:` only for commands the worker will need, comma or space
  separated (`Requires: go, gofmt`). The wrapper checks them before branching and
  fails in seconds if one is missing; do not use it for packages or prose.
- Name the files or packages in scope. If you cannot, the task is too broad.
- Add a `Read only:` line naming every file the worker may open, and nothing
  else. Every file it opens and every step it takes is re-sent at the next
  step: a restyle that opens 12 files costs about ten times one that opens 2.
  Point at the screen to imitate instead of letting it search for a pattern.
- Ask for whole-file writes when a file needs many changes; a series of small
  edits carries the old and the new text every time.
- Say "Do not commit" and "Do not touch files outside Scope".
- Keep it under ~30 lines. If the brief is longer than the change, do it yourself.
  The wrapper warns above `preflight.max_lines` (30 by default) and when
  `Read only:` names more than `preflight.max_read_only` entries (12 by default).
- Never include real user data, vault paths or secrets.

## 2. Run the handoff

```bash
handoff .handoff/task.md
```

Run it with the Bash tool's `timeout` set to `600000` (10 minutes). When the
plugin is enabled, `handoff` and `handoff-report` are already on the Bash tool's
`PATH`; otherwise run `install.sh` once. The default worker and model come from
`.handoff.json`; override them with `--worker` and `--model`. Use `--effort
low|medium` to keep the model at a lower reasoning budget, and `--dry-run` to
check the brief without spending quota. Add `--json` when you want one object
instead of the prose report. If the task is too big for one turn, prefer
splitting it into two briefs. For a worker that stops at a turn or time cap
(not a failure), `--continue-rounds 1` resumes the same session; the harness
never resumes quota, auth or hard errors and runs acceptance once at the end.

The report ends with `HANDOFF: OK` or `HANDOFF: FAILED <code> <reason>`; trust
that line and the exit code, not the worker's summary.

Use `--worker vibe` when the repo lists it as the fallback. Vibe's `--max-price`
may never fire when the provider prices the model at zero; in that case
`--max-turns` (default from `.handoff.json`) and `--timeout` are the brakes that
hold.

Quota is spent by round trips, not by brief length: each step re-sends the
whole conversation. Batch several related screens into one brief rather than
one brief per screen, and check `cache_read_tokens` in `.handoff/usage.csv`
after a run: over a million means the worker explored far more than it needed.
`handoff` with no arguments opens the management interface (overview, workers,
usage, history, settings, and a Planned view of what the design still owes).
`handoff status --json` is the same facts as one object; `handoff report --json`
is the run log. Both are safe to call from a script.

`handoff-report` ranks runs by token use and lists recent failures, with cost
per worker and model, which is the quickest way to see whether a worker is
getting cheaper over time. Where the CLI resolved the requested model to
something else, it says so: compare `requested` with `used` before drawing
conclusions about a model's price or quality.

The wrapper runs workers with their non-interactive permission flags, in a git
worktree of its own under `.handoff/worktrees/`, so your working tree is never
switched and two handoffs can run at once. Only use it in a trusted repo: a
worktree isolates the checkout, not the disk.

The wrapper refuses to run while a path listed in `refuse_if_exists` exists,
unless the matching `allow_refuse_env` variable is set for sample data only.

## 3. Review before accepting

Do not trust the summary; the diff and the tests are the truth. Start from the
report's digest instead of the whole diff: the `changed:` list gives each file
as `path +added -deleted`, with files outside Scope listed first and flagged,
and `--json` has the same data in `files` and `diffstat`, plus `warnings` and
the failing lines in `acceptance.summary`. Open in full only the files that
are outside Scope, larger than the brief implies, or central to the task. The
edits are uncommitted in the run's own worktree, so review there:

```bash
git -C .handoff/worktrees/handoff_<slug> diff
```

- Check every changed file against the brief.
- Read the warnings: the harness cross-checks the worker's `files_changed` list
  against the tree diff and flags reported-but-unchanged and changed-but-
  unreported files.
- Run the acceptance command yourself, in that worktree, even if the report says
  PASS.
- Look for out-of-scope edits, debug leftovers, missing error handling and weak
  tests. A test that only asserts what the code already does is not a test.
- Check `git status` and `git log` in the worktree; the worker must not commit.
- Stop if anything under a protected path was touched.

To finish, commit in the worktree and merge, or pass `--commit` on a run you
trust and the harness makes that commit itself after a passing acceptance:

```bash
git -C .handoff/worktrees/handoff_<slug> add -A
git -C .handoff/worktrees/handoff_<slug> commit -m "<what changed>"
git merge handoff/<slug>
```

`handoff prune` removes the worktrees whose work is already committed and keeps
the rest, so the directory does not grow one checkout per brief forever.

## 4. Accept or revise

If it passes, stop and tell the user the branch name, what changed and the
commands to commit and merge. **Do not commit, merge, push or delete the branch:
the user does that when they choose.** The worker cannot commit either (git
hooks refuse it); the only exception is `--commit`, which the user has to ask
for, and which commits on the handoff branch after a passing acceptance.

If it fails: one revision round, using the conversation id from the report:

```bash
handoff .handoff/task-rev.md --branch <branch> --conversation <id>
```

The revision brief must name the failing command and its output, and the exact
fix. Do not loop more than once; if it still fails, take over yourself or
re-scope the task.

Exit codes: 0 ok, 1 acceptance failed, 2 worker failed or said blocked, 3 brief
or setup problem, 4 a forbidden path was touched (undo it, never accept it).

## Optional: send the diff for review

For a risky, wide or unusual change you can offer to send the diff to workers
for review: `handoff review <branch>` sends it to up to three workers, each of
which reports correctness findings and edits nothing. It costs one real run per
reviewer, and it is never taken automatically — a review runs only when asked.
Its findings are claims to check against the code, not accepted conclusions.

```bash
handoff review <branch> [--workers a,b,c]          # send a diff to up to 3 workers
handoff review <branch> --dry-run                  # who, and the diff size; nothing spent
handoff review show [<id>] [--json]                # the grouped findings
handoff review mark <id> <n> confirmed|false-positive [--missed-by-claude]
handoff review stats [--json]                      # precision per worker and model
```
