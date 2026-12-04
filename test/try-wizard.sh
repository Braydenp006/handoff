#!/usr/bin/env bash
# test/try-wizard.sh — walk through the setup wizard without touching your setup
#
# The wizard writes two files: this repo's .handoff.json and your machine's
# ~/.config/handoff/config.json. Running it "for real" would edit the second
# one, so this makes a throwaway repo and points XDG_CONFIG_HOME, XDG_CACHE_HOME
# and XDG_STATE_HOME at a directory under it. Your own config, cache, credits
# and setup mark are never read or written.
#
# Your real CLIs stay on PATH, so the model lists are the real ones: `agy models`
# and `opencode models` answer, and the others print how to choose a model.
#
#   test/try-wizard.sh              a fresh sandbox, removed when the wizard exits
#   test/try-wizard.sh --keep       keep it, and print the paths to poke at
#   test/try-wizard.sh --repo DIR   use an existing repo (writes DIR/.handoff.json)
#   test/try-wizard.sh --line       the older line-by-line interview instead of
#                                   the screen (it asks on stdin, one question at
#                                   a time; `handoff init --wizard` is the same)
#   test/try-wizard.sh --force      the line wizard asks everything again, even
#                                   what is already set (implies --line)
#
# It needs a terminal: the screen is curses, and the line wizard reads answers
# from stdin. q closes the screen; the line wizard ends on its own.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KEEP=0
FORCE=""
REPO=""
LINE=0

while [[ $# -gt 0 ]]; do
  case "$1" in
  --keep) KEEP=1; shift ;;
  --repo) REPO="${2:?--repo needs a directory}"; shift 2 ;;
  --line) LINE=1; shift ;;
  --force) FORCE="--force"; LINE=1; shift ;;
  -h | --help)
    awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' \
      "${BASH_SOURCE[0]}"
    exit 0
    ;;
  *)
    echo "error: try-wizard takes --keep, --repo DIR, --line, --force and --help (got: $1)" >&2
    exit 3
    ;;
  esac
done

if [[ ! -t 0 || ! -t 1 ]]; then
  echo "error: the wizard asks questions, so run this from a terminal" >&2
  exit 3
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/handoff-try.XXXXXX")"
MADE=0
if [[ -n "$REPO" ]]; then
  REPO="$(cd "$REPO" && pwd)"
  ROOM="$REPO/.handoff-try"
  WORK="$REPO/.handoff-try"
  mkdir -p "$WORK"
else
  MADE=1
  REPO="$WORK/repo"
  mkdir -p "$REPO"
  git -C "$REPO" init -q
  git -C "$REPO" config user.email try@example.com
  git -C "$REPO" config user.name "handoff try"
  printf 'a file the worker could touch\n' >"$REPO/hello.txt"
  printf '.handoff/\n' >"$REPO/.gitignore"
  git -C "$REPO" add .
  git -C "$REPO" commit -qm "try the wizard"
fi

# The sandbox sees no machine config, so `handoff` treats this as a first run and
# the wizard asks everything it would ask a new machine.
export XDG_CONFIG_HOME="$WORK/xdg/config"
export XDG_CACHE_HOME="$WORK/xdg/cache"
export XDG_STATE_HOME="$WORK/xdg/state"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME"

cleanup() {
  if [[ "$KEEP" -eq 1 ]]; then
    printf '\nkept: %s\n' "$WORK"
  elif [[ "$MADE" -eq 1 ]]; then
    # The sandbox is a throwaway directory this script created; a repo you named
    # with --repo is never removed.
    rm -rf "$WORK"
  fi
}
trap cleanup EXIT

printf 'sandbox: %s\n' "$WORK"
printf 'repo:    %s\n' "$REPO"
printf 'config:  %s (yours is not touched)\n\n' "$XDG_CONFIG_HOME/handoff/config.json"

cd "$REPO"
if [[ "$LINE" -eq 1 ]] || ! command -v python3 >/dev/null 2>&1 ||
  [[ ! -x "$ROOT/bin/handoff-tui" ]]; then
  # The line interview: the same questions as words, and the way in for a
  # machine with no python3 (the screen needs it).
  [[ "$LINE" -eq 1 ]] || printf '(no python3 or no handoff-tui here: the line wizard)\n\n'
  # shellcheck disable=SC2086
  "$ROOT/bin/handoff" init --wizard $FORCE
else
  # What a first run of `handoff` shows: the setup screen, on its own, so q
  # leaves you back in the shell with the files written behind you.
  "$ROOT/bin/handoff-tui" --setup
fi

printf '\nwhat was written:\n'
for f in "$REPO/.handoff.json" "$XDG_CONFIG_HOME/handoff/config.json"; do
  [[ -f "$f" ]] || continue
  printf '  %s\n' "$f"
  jq . "$f" 2>/dev/null | sed 's/^/    /' || true
done

printf '\nto look at it later:\n'
printf '  cd %s\n' "$REPO"
printf '  export XDG_CONFIG_HOME=%s XDG_CACHE_HOME=%s XDG_STATE_HOME=%s\n' \
  "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME"
printf '  %s/bin/handoff            # the interface, in the sandbox\n' "$ROOT"
printf '  %s/bin/handoff models     # what each CLI offers\n' "$ROOT"
printf '  %s/bin/handoff doctor     # and whether a run could start\n' "$ROOT"
