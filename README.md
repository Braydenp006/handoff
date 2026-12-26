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

The suite has 50 fixtures in 17 categories: 20 medium, 18 hard, 6 harder, 2
deadly, 2 impossible, 1 deadliest and 1 opus killer. Each is a small repo with a check that decides pass or fail from the code
alone, and each model runs every fixture 3 times. A **harder** fixture hides
several related bugs across a few files under an exact written contract, and its
check compares hundreds of random inputs with a reference. The
three **orchestration** fixtures test the other side of a handoff: split a
feature into briefs for cheap workers (each brief's own acceptance command runs
with only the work it depends on done), judge five finished runs and merge what is
good, and get a feature built live by a scripted worker that guesses, reaches
outside its Scope and runs out of turns. A **deadly** fixture
needs a new algorithm, not a fix: a linear-time regex engine that must agree with
Python's `re`, and cron's next run time across daylight saving changes in ten
time zones. An **impossible** fixture is a rewrite against a long contract with
no outside oracle: a spreadsheet engine with exact fractions and its own error
rules, and a Raft log that must stay safe under random crashes and partitions. A
**deadliest** fixture is a SQL engine in pure Python that must return exactly
what SQLite 3.45 returns, type for type, on 6,000 recorded random statements,
and stay fast on 50,000-row tables. The **opus killer** fixture is the same SQL
engine from the same weak start with CTEs, window functions, `FILTER`,
`printf` and collations added, checked on 8,000 statements. Results as of 2026-12-07 for the first two tiers (suite samples only,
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

| Model | Harder | Deadly | Impossible | Deadliest | Opus killer |
| --- | --- | --- | --- | --- | --- |
| claude-opus-5-5 | 5 / 5 | 2 / 2 | 2 / 2 | 1 / 1 | not shown in 60 min |
| claude-sonnet-5-5 | not run | not run | not run | not run | not run |
| claude-haiku-5-5 | not run | not run | not run | not run | not run |

Sonnet and Haiku have not run these tiers yet: they need a signed-in `claude` CLI,
which the machine these samples ran on did not have.

Opus took about 19 minutes on the regex engine, about 6 and 4 minutes on the two
impossible fixtures, and about 45 minutes on the SQL engine. `handoff benchmark`
now gives the tiers above hard more time than the worker's everyday 420 seconds:
20 minutes for harder, 45 for deadly and 60 for impossible and deadliest (a
longer limit the repo already sets is kept, and `--timeout` still wins), so all
of these samples would fit.

The opus killer is the first fixture where no sample showed Opus passing inside
its 60 minutes, though it came close both times. In the first sample Opus could
run the check itself: its log shows all 8,000 statements matching at about 62
minutes, and it finished with the whole check passing at about 92.
In the second, run like `handoff benchmark` with the check hidden, Opus was
stopped after roughly an hour of work with 4 of 8,000 statements wrong (one bug
in frames that start after the current row) and every timed query fast enough.

Opus's first cron sample failed only on upper-case macros, which the fixture's README did not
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

Workers run with their non-interactive permission flags on a branch, with
protected paths refused. When bubblewrap (`bwrap`) works, the worker and the
acceptance command run in a sandbox: the disk is read-only except the worktree,
its run dir, the worktree's own git admin dir, a throwaway `/tmp` and
`~/.cache`, and (for the worker only) the CLI's own state dirs such as
`~/.claude` or `~/.codex`. `.git` objects, refs, hooks and config stay
read-only, so a worker cannot commit or plant a hook. `HANDOFF_SANDBOX=auto`
(the default) sandboxes whenever `bwrap` works and warns on every run when it
cannot; `on` or `--sandbox` refuses to run without it; `off` or `--no-sandbox`
turns it off. `HANDOFF_SANDBOX_WRITABLE` (colon-separated paths) lets more
through, such as `~/.cargo` for an acceptance command that downloads crates.
These are read from the environment only, so a repo's `.handoff.json` cannot
loosen them. The network is not blocked.

A repo's `.handoff.json` can choose the command each worker runs as and the
file sent to the model, so handoff only uses one it can tell is yours: the
repo's `origin` belongs to you (`trust.owners` in your user config, else
`git config github.user`, else the account `gh` is signed in as), or the repo
has no origin. Anyone else's asks first on a terminal (yes for this exact file,
always for that owner, or no and run on your own settings), and stops a
non-interactive run with what to rerun: `handoff trust` to keep this file, or
`HANDOFF_REPO_CONFIG=trust|ignore` for one run. A changed file asks again.

Whether or not the sandbox ran, the harness hashes `share/`, the repo's git
hooks and config and the worktree's `.git` file before and after each run, and a
change to any of them fails the run with exit 4. It also warns when files in
your main checkout changed during the run. In a benchmark sweep the hidden
check is copied to a private temp dir that the sandbox hides from the worker
and shows the acceptance read-only; with or without the sandbox it is hashed
when copied and again around the acceptance, so a sample whose check changed
fails. Without the sandbox a worker can still read it. The worker's own state dirs are
writable, so a worker could still change that CLI's settings; use a container or
VM if the code is untrusted, and never put real user data in a repo that is
handed to an outside model.

## License

MIT — see [LICENSE](LICENSE).
