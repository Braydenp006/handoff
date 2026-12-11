#!/usr/bin/env bash
# common.sh — the small helpers more than one command uses
#
# Sourced by bin/handoff; defines functions only, runs nothing.

# Build a JSON array from shell arguments, one element per line.
json_lines() {
  if [[ $# -gt 0 ]]; then
    printf '%s\n' "$@" | jq -R . | jq -s .
  else
    printf '[]'
  fi
}
# A forbidden entry covers that exact path and, as a folder, everything under it.
# It is matched by whole path parts: "secret" covers secret and secret/key, never
# secretary.txt.
is_forbidden() {
  local f="${1#./}" p
  for p in "${FORBIDDEN[@]}"; do
    p="${p#./}"; p="${p%/}"
    [[ -z "$p" ]] && continue
    [[ "$f" == "$p" || "$f" == "$p/"* ]] && return 0
  done
  return 1
}

# snap prints a tree hash of every file under one directory (tracked, new, not
# ignored), without touching the real index. Comparing two snaps shows exactly
# what changed, even when the tree already held uncommitted work.
snap() {
  local dir="$1" idx
  idx="$(mktemp)"
  rm -f "$idx"
  (
    cd "$dir" || exit 1
    # Start from HEAD: a fresh index would drop tracked files under an ignored
    # path (docs/ here), and the diff against HEAD's tree would call them deleted.
    GIT_INDEX_FILE="$idx" git read-tree HEAD >/dev/null 2>&1 || true
    GIT_INDEX_FILE="$idx" git add -A -- . >/dev/null 2>&1
    GIT_INDEX_FILE="$idx" git write-tree
  )
  rm -f "$idx"
}

# The harness lives outside the repo, so the tree diff cannot see a worker that
# edits it. Hash share/ before and after the run and treat a change like a
# forbidden path.
share_hash() {
  command -v sha256sum >/dev/null 2>&1 || return 0
  find "$SHARE_DIR" -type f -print0 2>/dev/null | sort -z | xargs -0 sha256sum 2>/dev/null | sha256sum | awk '{print $1}' || true
}
# The sandbox: bubblewrap with the whole filesystem read-only except the
# worktree, its run dir, the worktree's own git admin dir, a throwaway /tmp and
# ~/.cache, and (for the worker, not the acceptance command) the CLI's own
# state dirs that its adapter lists in adapter_state_paths. Objects, refs,
# hooks and config under .git stay read-only, so git cannot commit or plant a
# hook. HANDOFF_SANDBOX_WRITABLE (colon-separated) adds paths. Both settings are
# read from the environment only: a repo's .handoff.json cannot loosen them.
sandbox_usable() {
  command -v bwrap >/dev/null 2>&1 &&
    bwrap --ro-bind / / --dev /dev --proc /proc true >/dev/null 2>&1
}
# sandbox_args worker|accept: sets SANDBOX_ARGS to the bwrap prefix.
sandbox_args() {
  local kind="$1" git_dir cache p extra=()
  git_dir="$(git -C "$WT_PATH" rev-parse --absolute-git-dir)"
  cache="${XDG_CACHE_HOME:-$HOME/.cache}"
  SANDBOX_ARGS=(bwrap --die-with-parent --ro-bind / / --dev /dev --proc /proc --tmpfs /tmp)
  [[ -d "$cache" ]] && SANDBOX_ARGS+=(--tmpfs "$cache")
  SANDBOX_ARGS+=(--bind "$WT_PATH" "$WT_PATH" --bind "$RUN_DIR" "$RUN_DIR" --bind "$git_dir" "$git_dir")
  if [[ -n "${HANDOFF_SANDBOX_WRITABLE:-}" ]]; then IFS=: read -ra extra <<<"$HANDOFF_SANDBOX_WRITABLE"; fi
  if [[ "$kind" == worker ]]; then
    extra+=("${adapter_state_paths[@]+"${adapter_state_paths[@]}"}")
  fi
  for p in "${extra[@]+"${extra[@]}"}"; do
    if [[ -n "$p" && -e "$p" ]]; then SANDBOX_ARGS+=(--bind "$p" "$p"); fi
  done
  # A benchmark's hidden check: the worker never sees it, and the acceptance
  # command may read it but not change it.
  if [[ -n "${HANDOFF_GRADER_DIR:-}" && -d "$HANDOFF_GRADER_DIR" ]]; then
    if [[ "$kind" == worker ]]; then
      SANDBOX_ARGS+=(--tmpfs "$HANDOFF_GRADER_DIR")
    else
      SANDBOX_ARGS+=(--ro-bind "$HANDOFF_GRADER_DIR" "$HANDOFF_GRADER_DIR")
    fi
  fi
  SANDBOX_ARGS+=(--setenv TMPDIR /tmp --)
}
# grader_hash: every file of a benchmark's hidden check, so a change made while
# the worker or its code ran is caught. Bytecode a check leaves behind is not a
# change.
grader_hash() { # <dir>
  (cd "$1" 2>/dev/null &&
    find . -type f ! -name '*.pyc' ! -path '*/__pycache__/*' -print0 |
    LC_ALL=C sort -z | xargs -0 -r sha256sum) | sha256sum | awk '{print $1}'
}
# git_guard_hash: the repo's git hooks and config, and the worktree's .git
# pointer. None of them is in a diff, and a change to any of them runs code the
# next time the user (or handoff) runs git.
git_guard_hash() {
  local common
  common="$(cd "$REPO_ROOT" && cd "$(git rev-parse --git-common-dir)" && pwd)" || return 0
  {
    cat "$common/config" "$WT_PATH/.git" 2>/dev/null
    find "$common/hooks" -type f -print0 2>/dev/null | sort -z | xargs -0 -r sha256sum 2>/dev/null
  } | sha256sum | awk '{print $1}'
}
json_get() {
  jq -r "$1 // empty" "$RUN_DIR/last-run.json" 2>/dev/null || true
}
add_int() {
  if [[ "$2" =~ ^[0-9]+$ ]]; then
    printf '%s' "$(($1 + $2))"
  else
    printf '%s' "$1"
  fi
}

add_num() {
  awk -v a="${1:-0}" -v b="${2:-0}" 'BEGIN { printf "%.6f", (a + 0) + (b + 0) }'
}
