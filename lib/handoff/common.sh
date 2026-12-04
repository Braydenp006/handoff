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
is_forbidden() {
  local f="$1" p
  for p in "${FORBIDDEN[@]}"; do [[ "$f" == "$p"* ]] && return 0; done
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
