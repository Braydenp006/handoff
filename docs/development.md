# Development

[← back to the README](../README.md)

## Layout

```text
.claude-plugin/plugin.json       plugin manifest
.claude-plugin/marketplace.json  single-plugin catalog
bin/handoff                      entry point: resolves paths, sources lib/handoff/, runs main
bin/handoff-report               usage summary (also handoff report)
bin/handoff-tui                  entry point: puts lib/tui on the path, hands over to tui.cli
bin/handoff-session-hint         SessionStart hook: plan and delegate (session.hint)
hooks/hooks.json                 registers that hook for the plugin
lib/handoff/<command>.sh         the core, one file per command (sourced, never executed)
lib/handoff/run.sh               one run: guards, worktree, rounds, verdict, report
lib/tui/<concern>.py             the interface: style, fmt, core, quota, run, bench, views, screen, cli
commands/handoff.md              /handoff:handoff workflow
skills/handoff-brief/            skill: how to write a brief and run a worker cheaply
skills/handoff-tests/            skill: how to lay out tests so workers stay cheap
share/worker-card.md             instructions prepended to every brief
share/workers/<name>.sh          one adapter per worker CLI
share/meters/<name>.sh           an allowance no worker owns (Colab compute units)
share/workers/templates/         skeleton + provider presets for new workers
share/report.schema.json         worker report shape
share/hooks/                     git hooks that refuse commit and push
examples/.handoff.json           starting config for a new repo
examples/task.md                 annotated brief template
docs/TUI-DESIGN.md               design doc + what is built
test/                            fake-worker tests
install.sh                       shell install (binaries, /handoff, the two skills)
LICENSE                          MIT
```

## Tests

```bash
test/run.sh                              # every file in test/cases/, in order
test/run.sh test/cases/070-prices.sh     # one file, on its own
```

`test/lib.sh` holds the setup and shared fixtures; each feature has its own file
in `test/cases/`, and every file passes run on its own as well as in the full
suite. A new feature gets a new file, so a brief's `Acceptance:` runs that file
and a worker reads ~100 lines instead of the whole suite (the `handoff-tests`
skill, `skills/handoff-tests/SKILL.md`; `share/tests.md` links to it).

The tests use fake `agy` and `vibe` binaries on `PATH`; they do not call a real
model. They cover success, acceptance failure, forbidden scope, forbidden
writes, no-op runs, worker failure, report-vs-diff warnings,
`refuse_if_exists`, missing `Requires:` commands, preflight lint, `--json`
(including early failures), `--dry-run`, shared-harness tampering, auto-continue
(the round cap, hard errors, a missing conversation id, and vibe's resume), the
`handoff-report` summary, `doctor`/`init`, and worktree isolation (the user's
tree untouched, revision reuse, `--commit`, two runs in parallel, a legacy
branch, and `prune`), the cost columns and requested-vs-used reporting, and the
adapter contract (including an OpenCode event stream parsed without the CLI),
templates that refuse to run until finished, a provider preset delegating to
opencode, codex dropping `--json` on a resumed round, the benchmark engine (a
dry run that spends nothing, one branch/worktree/stored object/usage row per
combination, cost as `n/a` when the worker reports none, a result that disagrees
with `usage.csv` marked `DIFFERS`, an unfinished sample marked rather than
failed, the sweep's exit code, and `list`/`show`), the `status` object (with
and without a config, and with usage), every TUI view rendered through `--dump`,
and that `handoff-report --json` agrees with its own prose table, and quota:
codex's own rate limits read from a fixture rollout, a gap stated rather than
zeroed, the Claude probe mapped through a fake `curl` (5-hour, weekly and monthly
credits) including the ttl cache and a 401 reported as a 401, `status` carrying
the same object, the cache falling back to the user cache dir outside a repo,
`quota.mode`/`quota.ttl` written through `config`, and the bar reaching both the
CLI table and the TUI's Overview and Workers panel.

The Models tab is covered the same way: `--dump models` must render the
core's own table (including a cost nobody reported, a ledger row that disagrees
and the `saved` column), an empty list must say what is missing, and under a pty
the `b` → brief → plan gate must spend nothing until `y`, after which the sweep's
two samples and two usage rows exist.

Savings has its own cases, run against a fake `claude`: a baseline of `$0.50`
gives a `+$0.48` saving for a `$0.02` worker and `base` on claude's own row, a
sweep without claude says so, a worker that reports no cost is `n/a`, and a
claude sample that fails acceptance while a cheaper worker passes produces no
figure at all — only the reason. That fake is also the only test that runs the
claude adapter end to end, which is how its parser was found broken.

The Run view is covered twice over: `handoff-tui --plan` must be the core's own
dry run (a plan leaves no worktree and no usage row), and under a pty the
confirmation gate is driven for real — answering `n` must spend nothing, and
answering `y` must produce a `PASS` row in `usage.csv`. The screen is not the
proof; the log is. The Workers tab is driven the same way and its result is
checked in `.handoff.json`, and the layout is pinned from both ends: a 40-column
frame must not exceed 40 columns, and `HANDOFF_ASCII=1` must produce no box
characters at all.
