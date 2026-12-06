# wait: block until this repo's runs end, then one verdict line per run.
#
#   handoff wait [branch...] [--timeout S]
#
# A run writes .handoff/runs/<branch with / as _>/state.json while it goes, and
# leaves its result as a row of .handoff/usage.csv when it ends. So "running" is
# exactly "that state.json is still there and its pid answers kill -0": the file
# stays behind after a crash, which is why the pid decides.
#
# With no branch, every run alive right now is waited for. Naming branches waits
# for those; one that is not running is already done. Results are read from the
# newest usage.csv row of each branch. Exit 0 when every line is PASS, 2
# otherwise, 4 when --timeout (default 3600 s) runs out first.

wait_root() {
  git rev-parse --show-toplevel 2>/dev/null
}

wait_state_file() { # $1 root, $2 branch
  printf '%s/.handoff/runs/%s/state.json\n' "$1" "${2//\//_}"
}

wait_pid() { # $1 state.json -> pid, nothing when unreadable
  [[ -f "$1" ]] || return 0
  jq -r '.pid // 0' "$1" 2>/dev/null | head -1
}

wait_alive() { # $1 root, $2 branch
  local file pid
  file="$(wait_state_file "$1" "$2")"
  pid="$(wait_pid "$file")"
  [[ "$pid" =~ ^[0-9]+$ && "$pid" -gt 0 ]] || return 1
  kill -0 "$pid" 2>/dev/null
}

wait_live_branches() { # $1 root -> one branch per line
  local file dir branch
  for file in "$1"/.handoff/runs/*/state.json; do
    [[ -f "$file" ]] || continue
    dir="${file%/state.json}"
    dir="${dir##*/}"
    branch="$(jq -r '.branch // empty' "$file" 2>/dev/null | head -1)"
    [[ -n "$branch" ]] || branch="${dir//_//}"
    [[ -n "$branch" ]] || continue
    wait_alive "$1" "$branch" || continue
    printf '%s\n' "$branch"
  done
}

# wait_row: the newest usage.csv row of one branch, as
# "verdict<US>steps<US>tokens", or nothing when the branch has no row.
# Columns are looked up by name: old rows simply lack the newer ones.
wait_row() { # $1 usage.csv, $2 branch
  local file="$1" branch="$2"
  [[ -f "$file" ]] || return 0
  awk -F, -v b="$branch" '
    NR == 1 {
      for (i = 1; i <= NF; i++) idx[$i] = i
      next
    }
    ("branch" in idx) && NF >= idx["branch"] && $(idx["branch"]) == b {
      acc = ("acceptance" in idx) ? $(idx["acceptance"]) : ""
      stop = ("stop" in idx) ? $(idx["stop"]) : ""
      steps = ("steps" in idx) ? $(idx["steps"]) : ""
      tokens = ("total_tokens" in idx) ? $(idx["total_tokens"]) : ""
      found = 1
    }
    END {
      if (!found) exit 0
      if (acc == "PASS") v = "PASS"
      else if (acc ~ /^FAIL/) v = "FAIL"
      else if (stop == "quota_limit") v = "QUOTA"
      else v = "STOP " stop
      printf "%s\037%s\037%s\n", v, steps, tokens
    }' "$file"
}

cmd_wait() {
  local timeout=3600
  local branches=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --timeout)
      if [[ $# -lt 2 || ! "$2" =~ ^[0-9]+$ ]]; then
        printf 'error: --timeout needs a number of seconds\n' >&2
        return 3
      fi
      timeout="$2"
      shift 2
      continue
      ;;
    --timeout=*)
      if [[ ! "${1#--timeout=}" =~ ^[0-9]+$ ]]; then
        printf 'error: --timeout needs a number of seconds\n' >&2
        return 3
      fi
      timeout="${1#--timeout=}"
      ;;
    help | --help | -h)
      usage
      return 0
      ;;
    -*)
      printf 'error: unknown option: %s\n' "$1" >&2
      return 3
      ;;
    *) branches+=("$1") ;;
    esac
    shift
  done
  command -v jq >/dev/null 2>&1 || {
    printf 'error: jq is required\n' >&2
    return 3
  }
  local root
  root="$(wait_root)"
  [[ -n "$root" ]] || {
    printf 'error: not a git repo\n' >&2
    return 3
  }
  local targets=() b
  if [[ ${#branches[@]} -eq 0 ]]; then
    while IFS= read -r b; do
      [[ -n "$b" ]] && targets+=("$b")
    done < <(wait_live_branches "$root")
    if [[ ${#targets[@]} -eq 0 ]]; then
      printf 'nothing running\n'
      return 0
    fi
  else
    targets=("${branches[@]}")
  fi

  local deadline now left still
  deadline=$(($(date +%s) + timeout))
  while :; do
    still=()
    for b in "${targets[@]}"; do
      wait_alive "$root" "$b" && still+=("$b")
    done
    [[ ${#still[@]} -eq 0 ]] && break
    now="$(date +%s)"
    left=$((deadline - now))
    if [[ "$left" -le 0 ]]; then
      printf 'timed out; still running: %s\n' "${still[*]}" >&2
      return 4
    fi
    # Poll every 2 s, but never past the deadline: a short --timeout must fire.
    if [[ "$left" -lt 2 ]]; then sleep "$left"; else sleep 2; fi
  done

  local rc=0 row verdict steps tokens
  for b in "${targets[@]}"; do
    row="$(wait_row "$root/.handoff/usage.csv" "$b")"
    if [[ -z "$row" ]]; then
      printf '%s  no result recorded\n' "$b"
      rc=2
      continue
    fi
    IFS=$'\037' read -r verdict steps tokens <<<"$row"
    printf '%s  %s  %s steps  %s tokens\n' "$b" "$verdict" "${steps:-0}" "${tokens:-0}"
    [[ "$verdict" == "PASS" ]] || rc=2
  done
  return "$rc"
}
