# Possible optimizations

Ideas that were considered on 2026-12-03 and parked: each one is worth doing
only when the condition under "when" becomes true. Not a plan. The plans are
in `docs/batch4-plans.md`.

---

## Claude Code hooks (automation.md §5)

**What:** Claude Code lifecycle hooks that run handoff automation without
Claude having to remember to:

| hook | would do |
| --- | --- |
| SessionStart | print a compact repo/handoff state (`handoff status --json` digest: running runs, last failures, quota) |
| PostToolUse (Bash, after `handoff <brief>`) | reduce the run's report to the verdict, warnings, diffstat and `files` before Claude reads it |
| Stop | refuse to stop while a handoff worktree has an unreviewed passing run |
| PostCompact | re-inject the handoff state after a context compaction |

**Why parked:** every hook that fires adds text to Claude's context. That is
the cost this project exists to cut. Claude Code already injects git status
and a codebase map at session start, and `handoff --json` plus the new
`diffstat`/`files`/`acceptance.summary` fields already make a report short.
A hook that prints on every session would cost more tokens than it saves on
most sessions.

**When:** only if a measured pattern shows Claude repeatedly spending tokens
on the same thing a hook could do in zero. The best candidate is the PostToolUse
reducer: if reviewing a handoff report keeps costing more than about 2K tokens,
a hook that cuts it to the JSON fields above would pay for itself. Prevent
recursion by matching only `handoff <brief>` commands, never `handoff status`.

---

## CI workflow (githubworkflowsandtools.md, Phase A)

**What:** `.github/workflows/ci.yml` on push and pull request:

```yaml
name: ci
on: [push, pull_request, workflow_dispatch]
permissions: {contents: read}
jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@<pinned sha>
      - run: sudo apt-get install -y jq
      - run: for f in bin/handoff bin/handoff-report lib/handoff/*.sh share/workers/*.sh install.sh test/run.sh test/lib.sh test/cases/*.sh; do bash -n "$f"; done
      - run: python3 -m py_compile lib/tui/*.py
      - run: test/run.sh
```

Add ShellCheck only after a local pass shows how many existing warnings there
are (it is not installed here, so that count is unknown). A CI that fails on
day one for pre-existing warnings teaches everyone to ignore it.

**Why parked:** about 25 lines that cannot be run locally (no `act`), so a
handoff brief would be longer than the change. It saves no Claude tokens
directly. It catches regressions in a pushed branch, and the full suite is
already run before every push.

**When:** as soon as anyone other than the owner pushes or opens pull
requests, or when the full local suite before a push becomes the bottleneck.
Things to check first: the pty tests need `script(1)` (util-linux, present on
ubuntu-latest), and the suite must not depend on anything outside the repo
(it does not: fake CLIs, a fake `curl`, a local ECB fixture).

---

## Other parked items

- **Automatic test selection** (automation.md §3.3): mapping a diff to test
  files. Today the reviewer picks the files at merge (`handoff-tests` rule
  11), which takes seconds. Worth automating only if that choice starts
  missing breakages.
- **Repo context report, session state, extra reporting** (automation.md
  §3.1, §3.5, §3.6): would repeat what Claude Code, `handoff status` and
  `handoff-report` already provide.
- **Release automation, scheduled maintenance, GitHub agentic workflows**: the
  plugin is installed from git, nothing drifts on a schedule that CI can
  reach without the owner's credentials, and the repo has no issue traffic.
- **Vibe `include_project_context` off**: cannot be set per run (only in
  `~/.vibe/config.toml`, which would change the user's own sessions), and it is
  small (~300 characters in a handoff worktree).
