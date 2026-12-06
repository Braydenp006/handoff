# Install

[← back to the README](../README.md)

## As a Claude Code plugin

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

## Plan and delegate, in every session

The plugin ships a `SessionStart` hook (`hooks/hooks.json` →
`bin/handoff-session-hint`). It adds a short note to every Claude Code session:
treat a coding request as something to plan and split into handoff briefs; if
the request is not structured enough for briefs yet, say so *before* writing
code and plan it first; write code directly only where it is critical, and say
why. In a git repo with no `.handoff.json`, it also tells Claude to offer
`handoff init --yes` (and to run it only once you agree).

It is on by default. Turn it off per machine with
`handoff config --user set session.hint false`, or press `h` on the TUI's
Overview, where the `claude` row shows which way it is set.

A shell install (below) does not register hooks. To get the same note without
the plugin, add this to `~/.claude/settings.json`, using your checkout's path:

```json
{"hooks": {"SessionStart": [{"hooks": [{"type": "command",
  "command": "/path/to/handoff/bin/handoff-session-hint"}]}]}}
```

## In your shell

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

## Updating and removing

`handoff update` fast-forwards the checkout a shell install runs from and re-runs
`install.sh` for any new link. It refuses when the checkout has local changes or
commits the remote lacks, and says so. `handoff uninstall` removes the links
`install.sh` made, only those that point into this checkout (`--dry-run` lists
them first). `--purge` also deletes this machine's config, cache and run history
(`~/.config/handoff`, `~/.cache/handoff`, `~/.local/state/handoff`). Each repo's
`.handoff/` and `.handoff.json` stay, and so does the checkout. A plugin install
is Claude Code's: `/plugin update handoff` and `/plugin uninstall handoff`.

## Requirements

- `bash`, `git` and `jq`
- `curl` — for the live quota probes (claude's usage endpoint, Mistral's billing
  budget, OpenRouter's credits); `--local` needs none of it
- `timeout` from GNU coreutils (standard on Linux)
- `python3` — only for the management interface (`handoff` with no arguments).
  The plugin never needs it.
- one worker CLI on `PATH`: `agy`, `vibe`, `copilot` or `opencode`

Optional, and only for one thing each:

| optional | why you would want it | how |
| --- | --- | --- |
| `antigravity-usage` (+ Node) | agy's quota row: its bar, the plan credits left and the reset | `npm install -g antigravity-usage` then `antigravity-usage login` (or just run Antigravity in your IDE) |

Nothing else is a dependency. A missing optional tool is a stated gap in the
row it would have filled, never a failed run.
