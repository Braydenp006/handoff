# digest: what happened in this repo, in at most ~25 lines.
#
#   handoff digest
#
# Reads files and git only, so it stays well under a second: no `handoff
# status`, no doctor, no quota, no network. The session hook prints it once at
# startup, which is why it must never wait on anything.

# PASS when the acceptance starts with PASS, QUOTA when the run stopped on the
# quota, FAIL otherwise.
_digest_verdict() {
  if [[ "${2:-}" == quota_limit ]]; then
    printf 'QUOTA'
  elif [[ "${1:-}" == PASS* ]]; then
    printf 'PASS'
  else
    printf 'FAIL'
  fi
}

cmd_digest() {
  case "${1:-}" in
  help | --help | -h)
    usage
    return 0
    ;;
  "") ;;
  *)
    printf 'error: unknown option: %s\n' "$1" >&2
    return 3
    ;;
  esac
  local root
  if ! root="$(git rev-parse --show-toplevel 2>/dev/null)"; then
    printf 'error: not inside a git repository\n' >&2
    return 3
  fi

  # --- the one line that always prints ------------------------------------
  local branch dirty sha subject commit
  branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
  dirty="$(git status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
  sha="$(git log -1 --format=%h 2>/dev/null)"
  subject="$(git log -1 --format=%s 2>/dev/null)"
  subject="${subject:0:50}"
  if [[ -n "$sha" ]]; then
    commit="last commit $sha $subject"
  else
    commit="no commits yet"
  fi
  printf 'digest  %s · %s · %s uncommitted file(s) · %s\n' \
    "$(basename "$root")" "$branch" "$dirty" "$commit"

  local have_jq=0
  command -v jq >/dev/null 2>&1 && have_jq=1

  # A graphify graph, when one exists: the brief skill queries it before reading
  # source, so say it is there and how old, newest source file aside.
  local graph="$root/graphify-out/graph.json" age
  if [[ -f "$graph" ]]; then
    age=$((($(date +%s) - $(stat -c %Y "$graph" 2>/dev/null || stat -f %m "$graph")) / 86400))
    printf 'graph   graphify-out/graph.json, %sd old: graphify query "<question>" before reading source\n' "$age"
  fi

  # --- runs still going: a state.json whose pid answers kill -0 -----------
  if [[ "$have_jq" -eq 1 ]]; then
    local now st pid live_branch stage round started elapsed
    now="$(date +%s)"
    for st in "$root"/.handoff/runs/*/state.json; do
      [[ -f "$st" ]] || continue
      pid="$(jq -r '.pid // empty' "$st" 2>/dev/null)"
      [[ "$pid" =~ ^[0-9]+$ ]] || continue
      kill -0 "$pid" 2>/dev/null || continue
      live_branch="$(jq -r '.branch // empty' "$st" 2>/dev/null)"
      stage="$(jq -r '.stage // ""' "$st" 2>/dev/null)"
      round="$(jq -r '.round // ""' "$st" 2>/dev/null)"
      started="$(jq -r '.started // empty' "$st" 2>/dev/null)"
      elapsed=0
      [[ "$started" =~ ^[0-9]+$ ]] && elapsed=$(((now - started) / 60))
      printf 'running %s  %s round %s  %sm\n' \
        "$live_branch" "$stage" "$round" "$elapsed"
    done
  fi

  # --- usage.csv: the runs that happened here ------------------------------
  local file="$root/.handoff/usage.csv"
  if [[ ! -f "$file" ]]; then
    printf 'no runs yet\n'
    return 0
  fi
  local -a hdr
  IFS=, read -r -a hdr <<<"$(head -n 1 "$file")"
  local i i_ts=999 i_br=999 i_acc=999 i_stop=999 i_steps=999 i_tok=999
  for ((i = 0; i < ${#hdr[@]}; i++)); do
    case "${hdr[i]}" in
    timestamp) i_ts=$i ;;
    branch) i_br=$i ;;
    acceptance) i_acc=$i ;;
    stop) i_stop=$i ;;
    steps) i_steps=$i ;;
    total_tokens) i_tok=$i ;;
    esac
  done
  if [[ "$i_ts" -eq 999 || "$i_br" -eq 999 ]]; then
    printf 'no runs yet\n'
    return 0
  fi
  local -a r_ts=() r_br=() r_ver=() r_steps=() r_tok=() f=()
  local line
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    f=()
    IFS=, read -r -a f <<<"$line"
    r_ts+=("${f[i_ts]:-}")
    r_br+=("${f[i_br]:-}")
    r_ver+=("$(_digest_verdict "${f[i_acc]:-}" "${f[i_stop]:-}")")
    r_steps+=("${f[i_steps]:-0}")
    r_tok+=("${f[i_tok]:-0}")
  done < <(tail -n +2 "$file")

  # The newest mark of a branch wins; a marked run is not "open" any more.
  local -A mark_of=()
  local mb mv
  if [[ "$have_jq" -eq 1 ]]; then
    while IFS=$'\t' read -r mb mv; do
      [[ -n "$mb" ]] && mark_of["$mb"]="$mv"
    done < <(marks_json 2>/dev/null |
      jq -r '.marks[]? | [.branch, .verdict] | @tsv' 2>/dev/null)
  fi

  # --- open: the newest unmarked row of each branch, newest first ---------
  local n=${#r_br[@]} k shown=0
  local -A listed=()
  for ((k = n - 1; k >= 0 && shown < 8; k--)); do
    branch="${r_br[k]}"
    [[ -n "$branch" ]] || continue
    [[ -n "${listed[$branch]:-}" ]] && continue
    listed[$branch]=1
    [[ -n "${mark_of[$branch]:-}" ]] && continue
    printf 'open    %s  %s  not marked\n' "$branch" "${r_ver[k]}"
    shown=$((shown + 1))
  done

  # --- recent: the last six rows, newest first ----------------------------
  local ts
  shown=0
  for ((k = n - 1; k >= 0 && shown < 6; k--)); do
    ts="${r_ts[k]:0:16}"
    ts="${ts/T/ }"
    printf 'recent  %s  %s  %s  %s steps  %s tok' \
      "$ts" "${r_br[k]}" "${r_ver[k]}" "${r_steps[k]}" "${r_tok[k]}"
    [[ -n "${mark_of[${r_br[k]}]:-}" ]] &&
      printf '  [%s]' "${mark_of[${r_br[k]}]}"
    printf '\n'
    shown=$((shown + 1))
  done

  # --- briefs: .handoff/*.md no run has a brief.path for, newest first ----
  local -a ran=() pending=()
  local bp abs md skip j
  for bp in "$root"/.handoff/runs/*/brief.path; do
    [[ -f "$bp" ]] || continue
    ran+=("$(head -n 1 "$bp")")
  done
  while IFS= read -r md; do
    [[ -n "$md" ]] || continue
    abs="$md"
    skip=0
    for j in "${ran[@]:-}"; do
      if [[ -n "$j" && "$j" == "$abs" ]]; then
        skip=1
        break
      fi
    done
    [[ "$skip" -eq 1 ]] && continue
    pending+=("$(basename "$md")")
  done < <(ls -t "$root"/.handoff/*.md 2>/dev/null)
  if [[ ${#pending[@]} -gt 0 ]]; then
    local joined
    joined="$(printf '%s, ' "${pending[@]:0:8}")"
    printf 'briefs  not run yet: %s\n' "${joined%, }"
  fi
  return 0
}
