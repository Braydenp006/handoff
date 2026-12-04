#!/usr/bin/env bash
# review.sh — `handoff review <branch>`: a branch's diff out to workers for findings
#
# Nothing here edits the repo: the workers get a review-only brief, so their
# reports carry findings, not changes.

# review_usage: one place for the wording of the help lines.
review_usage() {
  cat <<'USAGE'
  handoff review <branch> [--workers a,b,c] [--dry-run]
  handoff review show [<id>] [--json]
  handoff review mark <id> <n> confirmed|false-positive [--missed-by-claude]
  handoff review stats [--json]
USAGE
}

# review_root: every review path below is relative to the repo root.
review_root() {
  cd "$(git rev-parse --show-toplevel 2>/dev/null)" 2>/dev/null || {
    printf 'error: run handoff review inside a git repository\n' >&2
    return 3
  }
}

# review_build_groups: fold the run reports' findings into groups.json.
# Findings from two workers land in one group when they point at the same file
# within three lines of each other; agreement is how many workers said it.
review_build_groups() {
  local dir="$1" f w stream=""
  for f in "$dir"/runs/*.json; do
    [[ -f "$f" ]] || continue
    w="$(basename "$f" .json)"
    stream+="$(jq -c --arg w "$w" \
      '(.findings // [])[]
       | {worker: $w, file: (.file // ""), line: (.line // 0),
          severity: (.severity // "low"), claim: (.claim // ""),
          evidence: (.evidence // "")}' "$f" 2>/dev/null)"$'\n'
  done
  printf '%s' "$stream" | jq -s '
    reduce .[] as $f (
      [];
      ([to_entries[]
        | select(.value.file == $f.file
                 and (((.value.line - $f.line) | if . < 0 then -. else . end) <= 3))]
       | .[0].key) as $i
      | if $i == null then
          . + [{file: $f.file, line: $f.line,
                severity: (if $f.severity == "high" then "high" else "low" end),
                claims: [{worker: $f.worker, claim: $f.claim, evidence: $f.evidence}]}]
        else
          .[$i].claims += [{worker: $f.worker, claim: $f.claim, evidence: $f.evidence}]
          | (if $f.severity == "high" then .[$i].severity = "high" else . end)
        end
    )
    | map(.agreement = ([.claims[].worker] | unique | length))
    | sort_by(-.agreement, (if .severity == "high" then 0 else 1 end), .file, .line)
    | to_entries
    | map(.value + {n: (.key + 1)})
    | map({n: .n, file: .file, line: .line, severity: .severity,
           agreement: .agreement, claims: .claims,
           status: (.status // "open"),
           missed_by_claude: (.missed_by_claude // false)})
  ' >"$dir/groups.json"
}

# review_show: the grouped findings of one review, as prose or as JSON.
review_show() {
  local id="" json=0 dir="" total

  while [[ $# -gt 0 ]]; do
    case "$1" in
    --json)
      json=1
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
      if [[ -z "$id" ]]; then
        id="$1"
      else
        printf 'error: unexpected argument: %s\n' "$1" >&2
        return 3
      fi
      shift
      ;;
    esac
  done

  review_root || return 3
  if [[ -n "$id" ]]; then
    dir=".handoff/reviews/$id"
  else
    # No id: the newest review dir, and review ids sort in the order they ran.
    for dir in .handoff/reviews/*/; do
      [[ -d "$dir" ]] && dir="${dir%/}"
    done
  fi
  [[ -n "$dir" && -f "$dir/manifest.json" ]] || {
    printf 'error: no such review: %s\n' "${id:-<newest>}" >&2
    return 3
  }
  [[ -f "$dir/groups.json" ]] || review_build_groups "$dir" || {
    printf 'error: cannot group the findings of %s\n' "$dir" >&2
    return 3
  }

  if [[ "$json" -eq 1 ]]; then
    cat "$dir/groups.json"
    return 0
  fi

  total="$(jq 'length' "$dir/groups.json")"
  printf 'review %s  %s  workers: %s\n' \
    "$(jq -r '.id // ""' "$dir/manifest.json")" \
    "$(jq -r '.branch // ""' "$dir/manifest.json")" \
    "$(jq -r '(.workers // []) | join(",")' "$dir/manifest.json")"
  jq -r --argjson total "$total" '
    .[] as $g
    | ("[\($g.n)/\($total)] "
       + (if $g.severity == "high" then "high" else "low " end)
       + "  \($g.file):\($g.line)  \($g.claims[0].claim // "")  (\($g.status))"),
      ($g.claims[1:][] | "      \(.claim)")
  ' "$dir/groups.json"
  return 0
}

# review_mark: record what one group turned out to be.
review_mark() {
  local id="" n="" status="" missed=0 dir count tmp

  while [[ $# -gt 0 ]]; do
    case "$1" in
    --missed-by-claude)
      missed=1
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
      if [[ -z "$id" ]]; then
        id="$1"
      elif [[ -z "$n" ]]; then
        n="$1"
      elif [[ -z "$status" ]]; then
        status="$1"
      else
        printf 'error: unexpected argument: %s\n' "$1" >&2
        return 3
      fi
      shift
      ;;
    esac
  done

  [[ -n "$id" && -n "$n" && -n "$status" ]] || {
    printf 'error: review mark needs <id> <n> confirmed|false-positive\n' >&2
    return 3
  }
  case "$status" in
  confirmed | false-positive) ;;
  *)
    printf 'error: status must be confirmed or false-positive: %s\n' "$status" >&2
    return 3
    ;;
  esac
  if [[ ! "$n" =~ ^[0-9]+$ ]]; then
    printf 'error: no such finding: %s\n' "$n" >&2
    return 3
  fi

  review_root || return 3
  dir=".handoff/reviews/$id"
  [[ -f "$dir/groups.json" ]] || {
    printf 'error: no such review: %s\n' "$id" >&2
    return 3
  }
  count="$(jq --argjson n "$n" '[.[] | select(.n == $n)] | length' "$dir/groups.json")"
  [[ "$count" -eq 1 ]] || {
    printf 'error: no such finding: %s\n' "$n" >&2
    return 3
  }

  tmp="$dir/groups.json.tmp"
  jq --argjson n "$n" --arg st "$status" --argjson missed "$missed" '
    map(if .n == $n
        then .status = $st
             | .missed_by_claude = (if $missed == 1 then true else .missed_by_claude end)
        else . end)
  ' "$dir/groups.json" >"$tmp" && mv "$tmp" "$dir/groups.json" || {
    printf 'error: cannot write %s\n' "$dir/groups.json" >&2
    rm -f "$tmp"
    return 3
  }
  printf 'marked %s %s %s\n' "$id" "$n" "$status"
  return 0
}

# review_stats: how each worker's findings turned out, over every review on disk.
review_stats() {
  local json=0 g dir tokens acc="" precision tpc w findings confirmed fp open missed tok
  local -a dirs=()

  while [[ $# -gt 0 ]]; do
    case "$1" in
    --json)
      json=1
      shift
      ;;
    -h | --help | help)
      review_usage
      return 0
      ;;
    *)
      printf 'error: unknown option: %s\n' "$1" >&2
      return 3
      ;;
    esac
  done

  review_root || return 3
  for g in .handoff/reviews/*/groups.json; do
    [[ -f "$g" ]] || continue
    dirs+=("$g")
  done

  for g in "${dirs[@]}"; do
    dir="$(dirname "$g")"
    tokens="$(
      local f
      for f in "$dir"/runs/*.json; do
        [[ -f "$f" ]] || continue
        jq -c --arg w "$(basename "$f" .json)" \
          '{key: $w, value: (.tokens.total // 0)}' "$f" 2>/dev/null
      done | jq -s 'from_entries' 2>/dev/null
    )"
    [[ -n "$tokens" ]] || tokens='{}'
    acc+="$(jq -c --argjson tokens "$tokens" '
      . as $groups
      | ($groups | map(.claims[] | .worker) | unique) as $claimed
      | (($tokens | keys) + $claimed | unique) as $ws
      | [$ws[] as $w
         | ([$groups[] | select(any(.claims[]; .worker == $w))]) as $mine
         | ([$mine[] | .claims[] | select(.worker == $w)] | length) as $findings
         | ([$mine[] | select(.status == "confirmed") | .claims[]
             | select(.worker == $w)] | length) as $confirmed
         | ([$mine[] | select(.status == "false-positive") | .claims[]
             | select(.worker == $w)] | length) as $fp
         | ([$mine[] | select(.status == "open") | .claims[]
             | select(.worker == $w)] | length) as $open
         | ([$mine[] | select(.status == "confirmed"
                              and .missed_by_claude == true)] | length) as $missed
         | (($tokens[$w] // 0) | tonumber) as $t
         | {worker: $w, findings: $findings, confirmed: $confirmed,
            false_positive: $fp, open: $open,
            precision: (if ($confirmed + $fp) == 0 then null
                        else ($confirmed / ($confirmed + $fp)) end),
            missed_by_claude: $missed, tokens: $t,
            tokens_per_confirmed: (if $confirmed == 0 then null
                                   else ($t / $confirmed) end)}]
    ' "$g")"$'\n'
  done

  if [[ "$json" -eq 1 ]]; then
    printf '%s' "$acc" | jq -s '
      [.[] | .[]] as $rows
      | ($rows | map(.worker) | unique) as $ws
      | {workers: [$ws[] as $w
                   | ([$rows[] | select(.worker == $w)]) as $r
                   | ($r | map(.findings) | add // 0) as $f
                   | ($r | map(.confirmed) | add // 0) as $c
                   | ($r | map(.false_positive) | add // 0) as $fp
                   | ($r | map(.open) | add // 0) as $o
                   | ($r | map(.missed_by_claude) | add // 0) as $m
                   | ($r | map(.tokens) | add // 0) as $t
                   | {worker: $w, findings: $f, confirmed: $c,
                      false_positive: $fp, open: $o,
                      precision: (if ($c + $fp) == 0 then null
                                  else ($c / ($c + $fp)) end),
                      missed_by_claude: $m, tokens: $t,
                      tokens_per_confirmed: (if $c == 0 then null
                                             else ($t / $c) end)}]}
    '
    return 0
  fi

  printf '%-10s %8s %10s %8s %6s %10s %7s %8s %10s\n' \
    worker findings confirmed false+ open precision missed tokens tok/conf
  printf '%s' "$acc" | jq -s -r '
    [.[] | .[]] as $rows
    | ($rows | map(.worker) | unique) as $ws
    | [$ws[] as $w
       | ([$rows[] | select(.worker == $w)]) as $r
       | ($r | map(.findings) | add // 0) as $f
       | ($r | map(.confirmed) | add // 0) as $c
       | ($r | map(.false_positive) | add // 0) as $fp
       | ($r | map(.open) | add // 0) as $o
       | ($r | map(.missed_by_claude) | add // 0) as $m
       | ($r | map(.tokens) | add // 0) as $t
       | [$w, $f, $c, $fp, $o,
          (if ($c + $fp) == 0 then null else ($c / ($c + $fp)) end),
          $m, $t,
          (if $c == 0 then null else ($t / $c) end)]
       | map(if . == null then "-" else tostring end)
       | @tsv]
    | .[]
  ' | while IFS=$'\t' read -r w findings confirmed fp open precision missed tok tpc; do
    [[ "$precision" == "-" ]] || precision="$(printf '%.2f' "$precision")"
    [[ "$tpc" == "-" ]] || tpc="$(printf '%.0f' "$tpc")"
    printf '%-10s %8s %10s %8s %6s %10s %7s %8s %10s\n' \
      "$w" "$findings" "$confirmed" "$fp" "$open" "$precision" "$missed" "$tok" "$tpc"
  done
  return 0
}

# cmd_review: build the diff, pick the workers, hand every worker the same brief.
cmd_review() {
  local branch="" workers_arg="" dry=0

  # Reading the record back and marking it up never touches a model.
  case "${1:-}" in
  show)
    shift
    review_show "$@"
    return $?
    ;;
  mark)
    shift
    review_mark "$@"
    return $?
    ;;
  stats)
    shift
    review_stats "$@"
    return $?
    ;;
  esac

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
  # The configured default_worker goes first: it is the cheap one the user chose
  # (vibe/deepseek), and an alphabetical cut would drop it for a paid worker.
  local -a workers=() list=()
  local w dw cfg_read
  cfg_read="$(cfg_merged "$PWD/.handoff.json" 2>/dev/null || true)"
  [[ -n "$cfg_read" ]] && dw="$(jq -r '.default_worker // empty' "$cfg_read" 2>/dev/null || true)"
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
      jq -r --arg dw "$dw" '
        [.workers[]? | select(.enabled and .installed and .name != "claude")
          | .name] as $free
        | [if ($free | index($dw)) != null then $dw else empty end]
          + ($free | map(select(. != $dw)))
        | .[0:3][]')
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
