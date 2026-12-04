#!/usr/bin/env bash
# review.sh — `handoff review <branch>`: a branch's diff out to workers for findings
#
# Nothing here edits the repo: the workers get a review-only brief, so their
# reports carry findings, not changes.

# review_usage: one place for the wording of the help lines.
review_usage() {
  cat <<'USAGE'
  handoff review <branch> [--workers a,b,c] [--dry-run]
USAGE
}

# cmd_review: build the diff, pick the workers, hand every worker the same brief.
cmd_review() {
  local branch="" workers_arg="" dry=0

  while [[ $# -gt 0 ]]; do
    case "$1" in
    --workers)
      workers_arg="${2:?--workers needs a comma-separated list}"
      shift 2
      ;;
    --dry-run)
      dry=1
      shift
      ;;
    -h | --help | help)
      review_usage
      return 0
      ;;
    -*)
      printf 'error: unknown option: %s\n' "$1" >&2
      return 3
      ;;
    *)
      if [[ -z "$branch" ]]; then
        branch="$1"
      else
        printf 'error: unexpected argument: %s\n' "$1" >&2
        return 3
      fi
      shift
      ;;
    esac
  done
  [[ -n "$branch" ]] || {
    printf 'error: review needs a branch: handoff review <branch> [--workers a,b]\n' >&2
    return 3
  }

  # Every path below is relative to the repo root, wherever this was run from.
  cd "$(git rev-parse --show-toplevel 2>/dev/null)" 2>/dev/null || {
    printf 'error: run handoff review inside a git repository\n' >&2
    return 3
  }

  # The diff. A live worktree is reviewed against the run's recorded base; a
  # plain branch against its merge-base with HEAD. Anything else is not ours.
  local key="${branch//\//_}" diff="" files="" base=""
  if [[ -d ".handoff/worktrees/$key" && -f ".handoff/runs/$key/base" ]]; then
    base="$(cat ".handoff/runs/$key/base")"
    diff="$(git diff-tree -p "$base" "$(snap ".handoff/worktrees/$key")")"
    files="$(git diff-tree -r --no-commit-id --name-only "$base" \
      "$(snap ".handoff/worktrees/$key")" | paste -sd' ' -)"
  elif git rev-parse --verify --quiet "$branch" >/dev/null 2>&1; then
    diff="$(git diff "$(git merge-base HEAD "$branch")" "$branch")"
    files="$(git diff --name-only "$(git merge-base HEAD "$branch")" "$branch" | paste -sd' ' -)"
  else
    printf 'error: no such branch: %s\n' "$branch" >&2
    return 3
  fi
  [[ -n "$diff" ]] || {
    printf 'error: nothing to review\n' >&2
    return 3
  }
  local diff_lines
  diff_lines="$(printf '%s\n' "$diff" | wc -l | tr -d ' ')"
  if [[ "$diff_lines" -gt 400 ]]; then
    printf 'error: diff is %s lines; review it in pieces (limit 400)\n' "$diff_lines" >&2
    return 3
  fi

  # Who reviews. No --workers means the installed, enabled workers the machine
  # has, claude excluded (it already wrote the code), at most three of them.
  local -a workers=() list=()
  local w
  if [[ -n "$workers_arg" ]]; then
    IFS=, read -r -a list <<<"$workers_arg"
    for w in "${list[@]}"; do
      w="${w//[[:space:]]/}"
      [[ -n "$w" ]] && workers+=("$w")
    done
    if [[ ${#workers[@]} -gt 3 ]]; then
      printf 'error: %s workers given; review takes at most 3\n' "${#workers[@]}" >&2
      return 3
    fi
    [[ ${#workers[@]} -gt 0 ]] || {
      printf 'error: no workers given: --workers a,b\n' >&2
      return 3
    }
  else
    while IFS= read -r w; do
      [[ -n "$w" ]] && workers+=("$w")
    done < <("$BIN_DIR/handoff" status --json 2>/dev/null |
      jq -r '[.workers[]? | select(.enabled and .installed and .name != "claude") | .name][0:3][]')
    [[ ${#workers[@]} -gt 0 ]] || {
      printf 'error: no workers available to review with\n' >&2
      return 3
    }
  fi

  # The review's identity on disk: a manifest, and the brief every worker gets.
  local id dir
  id="$(date -u +%Y%m%dT%H%M%SZ)"
  dir=".handoff/reviews/$id"
  mkdir -p "$dir"
  jq -n --arg id "$id" --arg branch "$branch" \
    --argjson workers "$(json_lines "${workers[@]}")" \
    --arg started_at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --argjson diff_lines "$diff_lines" \
    --arg files "$files" \
    '{id: $id, branch: $branch, workers: $workers, started_at: $started_at,
      diff_lines: $diff_lines, files: ($files | split(" "))}' >"$dir/manifest.json"

  {
    printf '# Task: review %s for correctness bugs\n' "$branch"
    printf 'Category: review\n'
    printf 'Scope: %s\n' "$files"
    printf 'Read only: %s\n' "$files"
    printf 'Do not touch: any file. This is a review: change nothing.\n'
    printf "Find correctness bugs in the diff below (wrong results, crashes, lost data, broken error handling; not style). Put each in the report's \`findings\`: file, line in the new file, severity high|low, a one-line claim, the evidence. Report nothing you cannot point to; no findings is a valid answer.\n"
    printf '```diff\n'
    printf '%s\n' "$diff"
    printf '```\n'
    printf 'Acceptance: `git diff --quiet && test -z "$(git status --porcelain)"`\n'
    printf 'Report: findings; files changed (none).\n'
  } >"$dir/brief.md"

  # --dry-run stops before anything runs.
  if [[ "$dry" -eq 1 ]]; then
    printf 'brief:   %s\n' "$dir/brief.md"
    printf 'workers: %s\n' "${workers[*]}"
    printf 'diff:    %s lines\n' "$diff_lines"
    return 0
  fi

  # Every worker gets the same brief, each on its own branch, in parallel.
  local verdict n ok=0
  mkdir -p "$dir/runs"
  for w in "${workers[@]}"; do
    "$BIN_DIR/handoff" "$dir/brief.md" --worker "$w" \
      --branch "handoff/review-$id-$w" --json >"$dir/runs/$w.json" &
  done
  wait
  for w in "${workers[@]}"; do
    verdict="$(jq -r '.verdict // "NONE"' "$dir/runs/$w.json" 2>/dev/null || printf 'NONE')"
    n="$(jq -r '(.findings // []) | length' "$dir/runs/$w.json" 2>/dev/null || printf '0')"
    printf '%s: %s, %s findings\n' "$w" "$verdict" "$n"
    [[ "$verdict" != "NONE" ]] && ok=1
  done
  printf 'next: handoff review show %s\n' "$id"
  [[ "$ok" -eq 1 ]] && return 0
  printf 'error: no worker produced a report\n' >&2
  return 3
}
