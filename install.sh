#!/usr/bin/env bash
# Install the handoff binary and the global /handoff command.
#
# Override the destinations if needed:
#   HANDOFF_BIN_DIR=/some/bin CLAUDE_COMMANDS_DIR=/some/commands ./install.sh

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="${HANDOFF_BIN_DIR:-$HOME/.local/bin}"
CMD_DIR="${CLAUDE_COMMANDS_DIR:-$HOME/.claude/commands}"
SKILL_DIR="${CLAUDE_SKILLS_DIR:-$HOME/.claude/skills}"

mkdir -p "$BIN_DIR" "$CMD_DIR" "$SKILL_DIR"
chmod +x "$ROOT/bin/handoff" "$ROOT/bin/handoff-report"
# The TUI is python3, stdlib only, and optional: a plugin-only user never needs it.
chmod +x "$ROOT/bin/handoff-tui" 2>/dev/null || true

ln -sfn "$ROOT/bin/handoff" "$BIN_DIR/handoff"
ln -sfn "$ROOT/bin/handoff-report" "$BIN_DIR/handoff-report"
ln -sfn "$ROOT/bin/handoff-tui" "$BIN_DIR/handoff-tui"
ln -sfn "$ROOT/commands/handoff.md" "$CMD_DIR/handoff.md"
# The skills are portable: any repo, any session, not only a /handoff run.
for skill in handoff-brief handoff-tests; do
  ln -sfn "$ROOT/skills/$skill" "$SKILL_DIR/$skill"
done

printf 'installed:\n'
printf '  %s -> %s\n' "$BIN_DIR/handoff" "$ROOT/bin/handoff"
printf '  %s -> %s\n' "$BIN_DIR/handoff-report" "$ROOT/bin/handoff-report"
printf '  %s -> %s\n' "$BIN_DIR/handoff-tui" "$ROOT/bin/handoff-tui"
printf '  %s -> %s\n' "$CMD_DIR/handoff.md" "$ROOT/commands/handoff.md"
for skill in handoff-brief handoff-tests; do
  printf '  %s -> %s\n' "$SKILL_DIR/$skill" "$ROOT/skills/$skill"
done
printf '\nAdd %s to PATH if it is not already there.\n' "$BIN_DIR"
