#!/usr/bin/env bash
# prune.sh — `handoff prune`: worktrees whose work is already committed
#
# Sourced by bin/handoff; defines functions only, runs nothing.
cmd_prune() {
  local force=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --force)
      force=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "error: prune takes --force and --help only (got: $1)" >&2
      exit 3
      ;;
    esac
  done

  local repo
  repo="$(git rev-parse --show-toplevel 2>/dev/null)" || {
    echo "error: run handoff prune inside a git repository" >&2
    exit 3
  }
  local root="$repo/.handoff/worktrees"
  if [[ ! -d "$root" ]]; then
    echo "no handoff worktrees in $repo"
    return 0
  fi

  git -C "$repo" worktree prune # drop admin entries for directories already gone

  local removed=0 kept=0 wt branch
  while IFS= read -r wt; do
    [[ -d "$wt" ]] || continue
    branch="$(git -C "$wt" rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
    if [[ -z "$branch" ]]; then
      printf 'keep    %s (not a git worktree)\n' "${wt#"$repo"/}"
      kept=$((kept + 1))
      continue
    fi
    if [[ -n "$(git -C "$wt" status --porcelain 2>/dev/null)" && "$force" -eq 0 ]]; then
      printf 'keep    %s (%s has uncommitted changes)\n' "${wt#"$repo"/}" "$branch"
      kept=$((kept + 1))
      continue
    fi
    if git -C "$repo" worktree remove --force "$wt" 2>/dev/null; then
      printf 'removed %s (%s)\n' "${wt#"$repo"/}" "$branch"
      removed=$((removed + 1))
    else
      printf 'keep    %s (git worktree remove failed)\n' "${wt#"$repo"/}"
      kept=$((kept + 1))
    fi
  done < <(find "$root" -mindepth 1 -maxdepth 1 -type d | sort)

  printf '\n%d removed, %d kept\n' "$removed" "$kept"
  printf 'branches are kept; delete one with: git branch -D <branch>\n'
}
