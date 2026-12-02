# handoff

Hand a scoped, mechanical coding task to a cheaper worker model. Claude writes
the brief and reviews the diff; the worker reads the repo, edits files and runs
the acceptance command. The harness creates a branch, snapshots the tree, runs
the worker headless and checks what changed.

Extracted from the Styli project's `tools/handoff.sh` so the same workflow can
be used in other repositories. The repository is both a Claude Code plugin and
its own single-plugin marketplace.

## Install

### As a Claude Code plugin (recommended for sharing)

In a Claude Code session:

```text
/plugin marketplace add Braydenp006/handoff
/plugin install handoff@handoff-harness
```

Or do both in one step (Claude Code 2.1.275 or later):

```text
/plugin install handoff --marketplace Braydenp006/handoff
```

Claude Code puts the plugin's `bin/` directory on the Bash tool's `PATH`, so
`handoff` and `handoff-report` work with no install script. The plugin command
is namespaced as `/handoff:handoff`.

Restart Claude Code after installing, or run `/reload-plugins`. The plugin is
Claude Code only: plugins with a top-level `bin/` directory are not installed on
claude.ai or in Cowork, which is fine because the worker CLIs run locally.

### In your shell

```bash
./install.sh
```

This symlinks:

- `~/.local/bin/handoff` → `bin/handoff`
- `~/.local/bin/handoff-report` → `bin/handoff-report`
- `~/.claude/commands/handoff.md` → `commands/handoff.md`

Override the destinations with `HANDOFF_BIN_DIR` and `CLAUDE_COMMANDS_DIR`.
This gives you the shorter `/handoff` command and the binaries in your own
terminal. Restart Claude Code after installing. To avoid a permission prompt,
add `Bash(handoff:*)` and `Bash(handoff-report:*)` to the repo's
`.claude/settings.json` allow list.

### Requirements

- `bash`, `git` and `jq`
- `timeout` from GNU coreutils (standard on Linux)
- one worker CLI on `PATH`: `agy`, `vibe` or `copilot`

## Per-repo config

Every repo needs a tracked `.handoff.json` at its root:

```json
{
  "forbidden": ["src/protected/", ".handoff.json"],
  "refuse_if_exists": [".env", "secrets"],
  "allow_refuse_env": "HANDOFF_ALLOW_SECRETS",
  "branch_prefix": "handoff/",
  "default_worker": "agy",
  "workers": {
    "agy": { "model": "gemini-4-hydrogen-high" },
    "vibe": {
      "model": "deepseek-v4-1-flash-1017",
      "max_turns": 20,
      "max_price": 0.5
    },
    "copilot": {}
  },
  "timeouts": { "worker": 420, "accept": 600 },
  "warnings": { "files": 25, "cache_read_tokens": 1000000 }
}
```

- `forbidden` — prefixes the worker must never change. A brief whose `Scope:`
  names one is refused; a run that touches one exits 4.
- `refuse_if_exists` — paths that must not exist while a run starts, such as
  real user data or secrets. The matching `allow_refuse_env` variable bypasses
  the check for sample data only.
- `workers` — the adapter name is `agy`, `vibe` or `copilot`. `command`
  overrides the executable name; `model` is passed to the worker; `effort`,
  `max_turns` and `max_price` are optional.
- `warnings` — thresholds for the "heavy run" and "large change" warnings.

Add `.handoff/` to `.gitignore`; it holds briefs, reports and `usage.csv`.
`examples/.handoff.json` is a starting point.

## Usage

Write a brief:

```markdown
# Task: restyle the conflict screen
Scope: src/screens/ConflictScreen.kt
Read only: ConflictScreen.kt, design/tokens.json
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
- `--sandbox` (agy), `--dirty-ok`, `--dry-run`

`--dry-run` resolves the config and prints the plan without spending quota.

## What a run does

1. Resolves `.handoff.json` and checks the brief's `Scope:` against `forbidden`.
2. Refuses to run while any `refuse_if_exists` path is present.
3. Creates `handoff/<slug>` (or reuses the current handoff branch) and records
   a tree snapshot in `.handoff/base-<branch>`.
4. Runs the worker with `share/worker-card.md` in front of the brief and git
   hooks that refuse commit and push.
5. Runs the `Acceptance:` command itself, then diffs the tree against the
   snapshot, checks for forbidden paths and checks that `share/` was not
   changed during the run.
6. Appends a row to `.handoff/usage.csv` and prints a compact report.

It never commits, merges or pushes. The user does that after reviewing.

## Report

```bash
handoff-report
handoff-report --since 2026-12-01
handoff-report --fails
```

`handoff-report` reads `.handoff/usage.csv` and summarizes pass rate, files
changed and cache-read tokens by worker and model.

## Exit codes

| Code | Meaning |
| --- | --- |
| 0 | ok |
| 1 | acceptance failed |
| 2 | worker failed or did not report `done` |
| 3 | brief, config or setup problem |
| 4 | a forbidden path was touched; undo it, never accept it |

## Safety model

This is a workflow gate, not a sandbox. Workers run with their non-interactive
permission flags on a branch, with a clean tree and protected paths refused.
The harness hashes `share/` before and after each run, so a worker that edits
the worker card, hooks or schema is caught. The git hooks are a speed bump, not
a security boundary: a determined worker could unset them. Use a container or
VM if the code is untrusted, and never put real user data in a repo that is
handed to an outside model.

## Publish from GitHub

The repository is already a marketplace: `.claude-plugin/marketplace.json` lists
the plugin with `"source": "./"`. Push it:

```bash
git push -u origin main
```

Anyone can then run the two install commands above. They need `git` and, for a
private repository, credentials already stored on their machine.

The repo ships with MIT; change `LICENSE` and the `license` field if you prefer
another, and update `repository`, `homepage` and `author` in
`.claude-plugin/plugin.json` if you fork it. Run:

```bash
claude plugin validate . --strict
```

To ship an update, bump `version` in `.claude-plugin/plugin.json` and push.
Users get it with `/plugin marketplace update handoff-harness` and
`/plugin update handoff@handoff-harness`, or automatically if they turn on
auto-update for the marketplace. Do not rename the plugin or the marketplace
after people have installed it.

The marketplace name is `handoff-harness`. If you change it before publishing,
update the install commands in this README; after publishing, existing installs
depend on it.

## Layout

```text
.claude-plugin/plugin.json       plugin manifest
.claude-plugin/marketplace.json  single-plugin catalog
bin/handoff                      harness (on PATH while the plugin is enabled)
bin/handoff-report               usage summary
commands/handoff.md              /handoff:handoff workflow
share/worker-card.md             instructions prepended to every brief
share/report.schema.json         worker report shape
share/hooks/                     git hooks that refuse commit and push
examples/.handoff.json           starting config for a new repo
test/                            fake-worker tests
install.sh                       shell install (binaries + /handoff)
LICENSE                          MIT
```

## Tests

```bash
test/run.sh
```

The tests use a fake `agy` on `PATH`; they do not call a real model. They cover
success, acceptance failure, forbidden scope, forbidden writes, no-op runs,
worker failure, `refuse_if_exists`, `--dry-run` and shared-harness tampering.
