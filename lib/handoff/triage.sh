# triage: hand one failing test's log to one worker, print the cause and fix.
#
#   handoff triage <log-file|-> [--worker w] [--dry-run]
#
# A failing run says a lot and asks for nothing: what failed is in the log, and
# what to do about it is one sentence. So the log's last 80 lines become a brief
# for a single worker: the files those lines name are its reading list, the
# answer comes back as one finding (the cause) whose evidence is the fix. The
# brief asks for no edit, and none is made here.

# triage_files: the repo files the log names, unique, in the order they appear,
# first 3. A token counts when it looks like path/to/file.ext or path:LINE and
# that path exists where the log was read (the repo root).
triage_files() {
  grep -oE '[A-Za-z0-9_./-]+\.[A-Za-z0-9_-]+(:[0-9]+)?' |
    sed 's/:[0-9]\{1,\}$//' |
    awk '!seen[$0]++' |
    while IFS= read -r tok; do
      [[ -f "$tok" ]] || continue
      printf '%s\n' "$tok"
    done |
    head -3
}

cmd_triage() {
  local log_arg="" worker="" dry=0

  while [[ $# -gt 0 ]]; do
    case "$1" in
    --worker)
      worker="${2:?--worker needs a worker name}"
      shift 2
      ;;
    --worker=*)
      worker="${1#--worker=}"
      shift
      ;;
    --dry-run)
      dry=1
      shift
      ;;
    -h | --help | help)
      usage
      return 0
      ;;
    -)
      if [[ -z "$log_arg" ]]; then
        log_arg="-"
      else
        printf 'error: unexpected argument: %s\n' "$1" >&2
        return 3
      fi
      shift
      ;;
    -*)
      printf 'error: unknown option: %s\n' "$1" >&2
      return 3
      ;;
    *)
      if [[ -z "$log_arg" ]]; then
        log_arg="$1"
      else
        printf 'error: unexpected argument: %s\n' "$1" >&2
        return 3
      fi
      shift
      ;;
    esac
  done
  [[ -n "$log_arg" ]] || {
    printf 'error: triage needs a log: handoff triage <log-file|->\n' >&2
    return 3
  }

  # The log, as text: stdin for "-", a readable file otherwise.
  local body=""
  if [[ "$log_arg" == "-" ]]; then
    body="$(cat)"
  else
    [[ -f "$log_arg" ]] || {
      printf 'error: triage needs a log: handoff triage <log-file|->\n' >&2
      return 3
    }
    body="$(cat "$log_arg")"
  fi
  [[ -n "${body//[[:space:]]/}" ]] || {
    printf 'error: the log is empty\n' >&2
    return 3
  }

  # Paths below are relative to the repo root, wherever this was run from.
  cd "$(git rev-parse --show-toplevel 2>/dev/null)" 2>/dev/null || {
    printf 'error: run handoff triage inside a git repository\n' >&2
    return 3
  }

  # Only the tail matters: the failure is at the end of a log, and the first
  # lines of a suite run are the ones that passed.
  body="$(printf '%s\n' "$body" | tail -n 80)"

  local files
  files="$(printf '%s\n' "$body" | triage_files | paste -sd' ' - || true)"

  # One worker: the one named, else the configured default. Triage is a single
  # question, so there is no list to cut.
  local w="$worker" cfg_read="" dw=""
  if [[ -z "$w" ]]; then
    cfg_read="$(cfg_merged "$PWD/.handoff.json" 2>/dev/null || true)"
    [[ -n "$cfg_read" ]] && dw="$(jq -r '.default_worker // empty' "$cfg_read" 2>/dev/null || true)"
    w="$dw"
  fi
  [[ -n "$w" ]] || {
    printf 'error: no worker to triage with\n' >&2
    return 3
  }

  local id dir
  id="$(date -u +%Y%m%dT%H%M%SZ)"
  dir=".handoff/triage/$id"
  mkdir -p "$dir"

  {
    printf '# Task: triage a failing test\n'
    printf 'Category: research\n'
    printf 'Scope: none\n'
    printf 'Read only: %s\n' "${files:-none}"
    printf 'Do not touch: any file. This is triage: change nothing.\n'
    printf "Say why the test below fails and the smallest fix. Put exactly one entry in the report's \`findings\`: file and line of the likely cause, severity high, claim = the cause in one line, evidence = the fix in one line. If you cannot tell, say so in the claim.\n"
    printf '```text\n'
    printf '%s\n' "$body"
    printf '```\n'
    printf 'Acceptance: `git diff --quiet && test -z "$(git status --porcelain)"`\n'
    printf 'Report: findings; files changed (none).\n'
  } >"$dir/brief.md"

  # --dry-run stops before anything runs.
  if [[ "$dry" -eq 1 ]]; then
    printf 'brief:  %s\n' "$dir/brief.md"
    printf 'worker: %s\n' "$w"
    return 0
  fi

  "$BIN_DIR/handoff" "$dir/brief.md" --worker "$w" \
    --branch "handoff/triage-$id" --json >"$dir/run.json"

  local verdict
  verdict="$(jq -r '.verdict // empty' "$dir/run.json" 2>/dev/null || true)"
  [[ -n "$verdict" ]] || {
    printf 'error: the worker produced no report\n' >&2
    return 3
  }
  printf 'triage  %s  %s\n' "$w" "$verdict"
  jq -r '(.findings // [])[]
    | "cause   \(.file):\(.line)  \(.claim)", "fix     \(.evidence)"' \
    "$dir/run.json" 2>/dev/null || true
  return 0
}
