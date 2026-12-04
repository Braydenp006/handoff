# mark: record how a run's diff fared at review.
#
#   handoff mark <branch> clean|fixed|rejected [note...]
#   handoff mark --list [--json]
#
# Each mark is one row in .handoff/marks.csv; a later mark of the same branch is
# another row, and the newest wins when read.

marks_file() {
  printf '%s/.handoff/marks.csv\n' "$(git rev-parse --show-toplevel)"
}

marks_json() {
  local file
  file="$(marks_file)"
  [[ -f "$file" ]] || {
    jq -nc '{marks: []}'
    return 0
  }
  tail -n +2 "$file" | jq -Rs '
    split("\n") | map(select(length > 0)) | reverse |
    map(split(",") | {timestamp: .[0], branch: .[1], verdict: .[2], note: ((.[3:] | join(",")) // "")}) |
    # newest first, so the first row seen for a branch is the one that counts
    reduce .[] as $m ([]; if any(.[]; .branch == $m.branch) then . else . + [$m] end) |
    {marks: .}'
}

marks_text() {
  marks_json | jq -r '.marks[] | .verdict + "  " + .branch + "  " + .note'
}

cmd_mark() {
  local json=0
  local args=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --list) args+=("$1") ;;
    --json) json=1 ;;
    help | --help | -h)
      usage
      return 0
      ;;
    *) args+=("$1") ;;
    esac
    shift
  done
  set -- "${args[@]}"
  command -v jq >/dev/null 2>&1 || {
    printf 'error: jq is required\n' >&2
    return 3
  }
  if [[ "${1:-}" == "--list" ]]; then
    shift
    if [[ $# -gt 0 ]]; then
      printf 'error: unknown option: %s\n' "$1" >&2
      return 3
    fi
    if [[ "$json" -eq 1 ]]; then
      marks_json
    else
      marks_text
    fi
    return 0
  fi
  if [[ $# -lt 2 ]]; then
    printf 'error: mark needs a branch and a verdict\n' >&2
    return 3
  fi
  local branch="$1" verdict="$2"
  shift 2
  case "$verdict" in
  clean | fixed | rejected) ;;
  *)
    printf 'error: verdict must be clean, fixed or rejected\n' >&2
    return 3
    ;;
  esac
  local root file
  root="$(git rev-parse --show-toplevel)"
  file="$root/.handoff/marks.csv"
  mkdir -p "$root/.handoff"
  local note
  note="$(printf '%s ' "$@")"
  note="${note% }"
  note="${note//,/;}"
  local branch_col="" row match=""
  [[ -f "$root/.handoff/usage.csv" ]] &&
    branch_col="$(head -n 1 "$root/.handoff/usage.csv" | awk -F, '{for (i=1; i<=NF; i++) if ($i == "branch") print i}')"
  if [[ -n "$branch_col" ]]; then
    while IFS=, read -r -a row; do
      if [[ "${row[$((branch_col - 1))]}" == "$branch" ]]; then
        match=1
        break
      fi
    done < <(tail -n +2 "$root/.handoff/usage.csv")
  fi
  if [[ -z "$match" ]]; then
    printf 'error: no run in .handoff/usage.csv for branch: %s\n' "$branch" >&2
    return 3
  fi
  if [[ ! -f "$file" ]]; then
    printf 'timestamp,branch,verdict,note\n' >"$file"
  fi
  printf '%s,%s,%s,%s\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$branch" "$verdict" "$note" >>"$file"
  printf 'marked %s: %s\n' "$branch" "$verdict"
  return 0
}
