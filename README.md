# handoff

Hand a scoped, mechanical coding task to a cheaper worker model. Claude writes
the brief and reviews the diff; the worker reads the repo, edits files and runs
the acceptance command. The harness creates a branch, snapshots the tree, runs
the worker headless and checks what changed.

## Install

In a Claude Code session:

```text
/plugin marketplace add Braydenp006/handoff
/plugin install handoff@handoff-harness
```

Or from a checkout, in your shell: `./install.sh`.

Requires `bash`, `git`, `jq`, GNU `timeout`, and one worker CLI on `PATH`
(`agy`, `vibe`, `copilot`, `opencode`, `codex` or `claude`). `python3` is needed
only for the management interface. Details, the session hook and optional tools:
[docs/install.md](docs/install.md).

## Quick start

```bash
handoff init                 # in your repo: writes .handoff.json, ignores .handoff/
handoff doctor               # checks the setup
handoff .handoff/task.md     # runs one brief
handoff                      # the management interface (TUI)
```

A brief:

```markdown
# Task: restyle the conflict screen
Scope: src/screens/ConflictScreen.kt
Read only: ConflictScreen.kt, design/tokens.json
Requires: ./gradlew
Do not touch: anything outside Scope. Do not commit.
Acceptance: `./gradlew assembleDebug`
Report: files changed, tests run, uncertainties. Do not commit.
```

Every run happens in its own worktree on a `handoff/<slug>` branch. Nothing is
committed, merged or pushed unless you pass `--commit`; you review the diff and
merge it yourself.

## Benchmark results

The suite has 43 fixtures in 16 categories: 20 medium, 16 hard, 5 harder and 2
deadly. Each is a small repo with a check that decides pass or fail from the code
alone, and each model runs every fixture 3 times. A **harder** fixture hides
several related bugs across a few files under an exact written contract, and its
check compares hundreds of random inputs with a reference. A **deadly** fixture
needs a new algorithm, not a fix: a linear-time regex engine that must agree with
Python's `re`, and cron's next run time across daylight saving changes in ten
time zones. Results as of 2026-12-07 for the first two tiers (suite samples only,
not real briefs):

| Worker:model | Passed | Hard | Medium | Harder | Deadly |
| --- | --- | --- | --- | --- | --- |
| vibe:deepseek-v4-1-flash-1017 | 108 / 108 | 48 / 48 | 60 / 60 | not run | not run |
| vibe:zai-glm-5-3-flash | 101 / 108 | 42 / 48 | 59 / 60 | not run | not run |
| vibe:mistral-small-4 | 86 / 108 | 30 / 48 | 56 / 60 | not run | not run |
| vibe:ministral-3-14b | 69 / 108 | 30 / 48 | 39 / 60 | not run | not run |
| opencode:nemotron-3.5-super-vl-free | 31 / 33 | not run | 31 / 33 | not run | not run |
| claude:haiku | 108 / 108 | 48 / 48 | 60 / 60 | not run | not run |
| agy:gemini-4-hydrogen-medium | 108 / 108 | 48 / 48 | 60 / 60 | not run | not run |

First samples on the new tiers, 2026-12-11. These ran outside `handoff benchmark`:
each fixture was given once to a Claude Code subagent with the same brief and the
same hidden check, and no worker timeout applied.

| Model | Harder | Deadly |
| --- | --- | --- |
| claude-opus-5-5 | 5 / 5 | 2 / 2 |
| claude-sonnet-5-5 | not run | not run |
| claude-haiku-5-5 | not run | not run |

Opus took about 19 minutes on the regex engine, well past the worker's 420 second
limit, so through `handoff` that sample would most likely have timed out. Its first
cron sample failed only on upper-case macros, which the fixture's README did not
yet say were allowed; the README now says so, and the rerun passed.

Read it with two caveats. deepseek, haiku and Hydrogen all pass every medium and
hard fixture, so those two tiers cannot tell them apart from a better model; the
harder and deadly tiers are there to do that, and none of those three has run them yet. A model that has not run the hard fixtures (opencode) is not comparable
on its percentage, so `handoff recommend` counts the fixtures a model never ran
against it ([how](docs/benchmark.md#how-handoff-recommend-scores-a-model)).

**Models not benchmarked on purpose.** The larger models are not used as workers
here: Gemini 4 Neon and Carbon, and Claude Sonnet and Opus (through agy or
directly). They are the ones that would burn the most of a plan's usage for work
the cheaper models already pass, so only the cheap tier of each provider is
measured. Nothing stops you running them: `handoff benchmark --suite all
--workers agy --models gemini-4-neon-medium`.

`handoff benchmark missing --workers W --models M` lists what a model still lacks,
and `m` on a model in the Models tab runs it. The numbers above come from
`handoff report`; run it on your own repo to see yours.

## Documentation

| Doc | What is in it |
| --- | --- |
| [Install](docs/install.md) | plugin and shell install, the plan-and-delegate session hook, requirements |
| [Running a handoff](docs/usage.md) | briefs, options, models and presets, what a run does, worktrees, review, exit codes |
| [Configuration](docs/configuration.md) | the setup wizard, machine defaults vs per-repo settings, `.handoff.json` |
| [Workers](docs/workers.md) | the worker CLIs, adding a provider, slim sessions |
| [Management interface](docs/tui.md) | the TUI's tabs and keys |
| [Report and benchmark](docs/benchmark.md) | the run log, sweeping a brief across workers and models |
| [Prices, quota and credits](docs/costs.md) | typed prices, currency, live quota, subscription credits |
| [Development](docs/development.md) | repository layout and tests |

## Safety model

This is a workflow gate, not a sandbox. Workers run with their non-interactive
permission flags on a branch, with a clean tree and protected paths refused.
The harness hashes `share/` before and after each run, so a worker that edits
the worker card, hooks or schema is caught. A worktree isolates the checkout,
not the disk: a worker can still write outside it through an absolute path. The
git hooks are a speed bump, not a security boundary: a determined worker could
unset them. Use a container or VM if the code is untrusted, and never put real
user data in a repo that is handed to an outside model.

## License

MIT — see [LICENSE](LICENSE).
