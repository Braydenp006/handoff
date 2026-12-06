# digest: what happened in this repo, in at most ~25 lines.
#
#   handoff digest
#
# Reads files and git only, so it stays well under a second: no `handoff
# status`, no doctor, no quota, no network. The session hook prints it once at
# startup, which is why it must never wait on anything.
#
# It is a snapshot of the moment it runs: the branch, the open and merged work
# and the files still waiting are as they are now, and the first line says when
# that moment was.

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

# A branch name short enough for one line: no handoff/ prefix, 40 chars max.
_digest_short() {
  local name="${1:-}"
  name="${name#handoff/}"
  if [[ ${#name} -gt 40 ]]; then
    name="${name:0:39}…"
  fi
  printf '%s' "$name"
}

# Finished: the branch is gone, or it has no worktree left and sits inside HEAD.
# A run leaves its work uncommitted in .handoff/worktrees/<branch>, so a branch
# can be an ancestor of HEAD while its work was never merged: a live worktree
# means the work still waits for you.
_digest_merged() {
  local branch="${1:-}" root="${2:-}"
  git rev-parse --verify --quiet "refs/heads/$branch" >/dev/null 2>&1 || return 0
  [[ -d "$root/.handoff/worktrees/${branch//\//_}" ]] && return 1
  git merge-base --is-ancestor "$branch" HEAD >/dev/null 2>&1
}

# The names under `## God Nodes` in the graph report, first four, as one list.
# awk stops at the next heading or after four names, so the report is never read
# whole.
_digest_core() {
  awk '
    /^## God Nodes/ { inside = 1; next }
    inside && /^## / { exit }
    inside && match($0, /`[^`]+`/) {
      printf "%s%s", (n++ ? ", " : ""), substr($0, RSTART + 1, RLENGTH - 2)
      if (n >= 4) exit
    }
  ' "${1:-}" 2>/dev/null
}

# Where we left off: the newest run's brief title, its branch, verdict and day.
# The title is the brief's `# Task: ` line; without a brief that still exists,
# or without that line, the branch's short name stands in for it.
_digest_left() {
  local root="${1:-}" file hdr i i_ts=999 i_br=999 i_acc=999 i_stop=999
  file="$root/.handoff/usage.csv"
  [[ -f "$file" ]] || return 0
  IFS=, read -r -a hdr <<<"$(head -n 1 "$file")"
  for ((i = 0; i < ${#hdr[@]}; i++)); do
    case "${hdr[i]}" in
    timestamp) i_ts=$i ;;
    branch) i_br=$i ;;
    acceptance) i_acc=$i ;;
    stop) i_stop=$i ;;
    esac
  done
  [[ "$i_ts" -eq 999 || "$i_br" -eq 999 ]] && return 0
  local -a last=() f=()
  local line
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    f=()
    IFS=, read -r -a f <<<"$line"
    last=("${f[@]}")
  done < <(tail -n +2 "$file")
  local br="${last[i_br]:-}" ts="${last[i_ts]:-}"
  [[ -n "$br" ]] || return 0
  local brief bp first title
  brief="$root/.handoff/runs/${br//\//_}/brief.path"
  title=""
  if [[ -f "$brief" ]]; then
    bp="$(head -n 1 "$brief")"
    if [[ -n "$bp" && -f "$bp" ]]; then
      first="$(head -n 1 "$bp")"
      [[ "$first" == '# Task: '* ]] && title="${first#\# Task: }"
    fi
  fi
  [[ -n "$title" ]] || title="$(_digest_short "$br")"
  if [[ ${#title} -gt 80 ]]; then
    title="${title:0:79}…"
  fi
  printf 'left    %s (%s, %s, %s)\n' \
    "$title" "$(_digest_short "$br")" \
    "$(_digest_verdict "${last[i_acc]:-}" "${last[i_stop]:-}")" "${ts:0:10}"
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
  if [[ ${#subject} -gt 50 ]]; then
    subject="${subject:0:50}"
    subject="${subject% *}…"
  fi
  if [[ -n "$sha" ]]; then
    commit="last commit $sha $subject"
  else
    commit="no commits yet"
  fi
  printf 'digest  %s · %s · %s uncommitted file(s) · %s · as of %s\n' \
    "$(basename "$root")" "$branch" "$dirty" "$commit" "$(date '+%F %H:%M')"

  local have_jq=0
  command -v jq >/dev/null 2>&1 && have_jq=1

  # A graphify graph, when one exists: the brief skill queries it before reading
  # source, so say it is there and how old, newest source file aside.
  local graph="$root/graphify-out/graph.json" report age core
  if [[ -f "$graph" ]]; then
    age=$((($(date +%s) - $(stat -c %Y "$graph" 2>/dev/null || stat -f %m "$graph")) / 86400))
    report="$root/graphify-out/GRAPH_REPORT.md"
    core=""
    [[ -f "$report" ]] && core="$(_digest_core "$report")"
    if [[ -n "$core" ]]; then
      printf 'graph   graphify-out/graph.json, %sd old, core: %s: graphify query "<question>" before reading source\n' \
        "$age" "$core"
    else
      printf 'graph   graphify-out/graph.json, %sd old: graphify query "<question>" before reading source\n' "$age"
    fi
  fi

  # --- where we left off: right under the graph, before anything else ------
  _digest_left "$root"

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
  # A merged branch is not open work: it is finished and only waits for a mark.
  local n=${#r_br[@]} k shown=0
  local -A listed=()
  local -a merged_br=() merged_ver=()
  for ((k = n - 1; k >= 0; k--)); do
    branch="${r_br[k]}"
    [[ -n "$branch" ]] || continue
    [[ -n "${listed[$branch]:-}" ]] && continue
    listed[$branch]=1
    [[ -n "${mark_of[$branch]:-}" ]] && continue
    if _digest_merged "$branch" "$root"; then
      merged_br+=("$branch")
      merged_ver+=("${r_ver[k]}")
      continue
    fi
    [[ "$shown" -lt 8 ]] || continue
    printf 'open    %s  %s  not marked\n' "$(_digest_short "$branch")" "${r_ver[k]}"
    shown=$((shown + 1))
  done

  # --- merged: unmarked work that landed, failing ones first so they show --
  local m=${#merged_br[@]}
  if [[ "$m" -gt 0 ]]; then
    local names="" more="" j nfail=0 nquota=0 detail="merged or deleted"
    local -a order=()
    for ((j = 0; j < m; j++)); do
      case "${merged_ver[j]}" in
      FAIL) order+=("$j"); nfail=$((nfail + 1)) ;;
      QUOTA) order+=("$j"); nquota=$((nquota + 1)) ;;
      esac
    done
    for ((j = 0; j < m; j++)); do
      case "${merged_ver[j]}" in
      FAIL | QUOTA) ;;
      *) order+=("$j") ;;
      esac
    done
    if [[ "$nfail" -gt 0 || "$nquota" -gt 0 ]]; then
      detail+="; "
      [[ "$nfail" -gt 0 ]] && detail+="$nfail FAIL"
      if [[ "$nquota" -gt 0 ]]; then
        [[ "$nfail" -gt 0 ]] && detail+=", "
        detail+="$nquota QUOTA"
      fi
    fi
    for ((j = 0; j < m && j < 3; j++)); do
      names+="${names:+, }$(_digest_short "${merged_br[${order[j]}]}")"
    done
    [[ "$m" -gt 3 ]] && more=", +$((m - 3)) more"
    printf 'merged  %s unmarked (%s): %s%s  run: handoff mark <branch> clean|fixed|rejected "note"\n' \
      "$m" "$detail" "$names" "$more"
  fi

  # --- recent: the last six rows in one line, then the ones that went wrong
  local ts first last_ts="" runs=0 pass=0 fail=0 quota=0 tok=0 t heavy=""
  local h_i=-1 h_tok=-1
  local from=$((n > 6 ? n - 6 : 0))
  for ((k = n - 1; k >= from; k--)); do
    runs=$((runs + 1))
    case "${r_ver[k]}" in
    PASS) pass=$((pass + 1)) ;;
    QUOTA) quota=$((quota + 1)) ;;
    *) fail=$((fail + 1)) ;;
    esac
    if [[ "${r_tok[k]}" =~ ^[0-9]+$ ]]; then
      tok=$((tok + r_tok[k]))
      # Ties go to the newer row, and this loop starts at the newest one.
      if [[ "${r_tok[k]}" -gt "$h_tok" ]]; then
        h_tok="${r_tok[k]}"
        h_i=$k
      fi
    fi
    [[ -n "$last_ts" ]] || last_ts="${r_ts[k]}"
  done
  if [[ "$runs" -gt 0 ]]; then
    ts="${last_ts:0:16}"
    ts="${ts/T/ }"
    if [[ "$h_i" -ge 0 ]]; then
      heavy="heaviest $(_digest_short "${r_br[h_i]}") ${r_steps[h_i]} steps $((h_tok / 1000))k tok, "
    fi
    printf 'recent  %s runs, %s PASS %s FAIL %s QUOTA, %s tok, %slast %s\n' \
      "$runs" "$pass" "$fail" "$quota" "$tok" "$heavy" "$ts"
    for ((k = n - 1; k >= from; k--)); do
      [[ "${r_ver[k]}" == PASS ]] && continue
      ts="${r_ts[k]:0:16}"
      ts="${ts/T/ }"
      printf 'recent  %s  %s  %s  %s steps  %s tok' \
        "$ts" "$(_digest_short "${r_br[k]}")" "${r_ver[k]}" "${r_steps[k]}" "${r_tok[k]}"
      [[ -n "${mark_of[${r_br[k]}]:-}" ]] &&
        printf '  [%s]' "${mark_of[${r_br[k]}]}"
      printf '\n'
    done
  fi

  # --- briefs: .handoff/*.md no run has a brief.path for, newest first ----
  # Only briefs younger than the last run: an older one is history, not a job.
  local -a ran=() pending=()
  local bp abs md skip j2 newest=0 mine ep
  for bp in "$root"/.handoff/runs/*/brief.path; do
    [[ -f "$bp" ]] || continue
    ran+=("$(head -n 1 "$bp")")
  done
  for ((k = 0; k < n; k++)); do
    [[ -n "${r_ts[k]}" ]] || continue
    ep="$(date -d "${r_ts[k]}" +%s 2>/dev/null)" || ep=""
    [[ "$ep" =~ ^[0-9]+$ ]] || continue
    [[ "$ep" -gt "$newest" ]] && newest=$ep
  done
  while IFS= read -r md; do
    [[ -n "$md" ]] || continue
    abs="$md"
    skip=0
    for j2 in "${ran[@]:-}"; do
      if [[ -n "$j2" && "$j2" == "$abs" ]]; then
        skip=1
        break
      fi
    done
    [[ "$skip" -eq 1 ]] && continue
    if [[ "$newest" -gt 0 ]]; then
      mine="$(stat -c %Y "$md" 2>/dev/null || stat -f %m "$md" 2>/dev/null)" || mine=""
      if [[ "$mine" =~ ^[0-9]+$ && "$mine" -le "$newest" ]]; then
        continue
      fi
    fi
    pending+=("$(basename "$md")")
  done < <(ls -t "$root"/.handoff/*.md 2>/dev/null)
  if [[ ${#pending[@]} -gt 0 ]]; then
    local joined
    joined="$(printf '%s, ' "${pending[@]:0:3}")"
    joined="${joined%, }"
    [[ ${#pending[@]} -gt 3 ]] && joined+=" (+$((${#pending[@]} - 3)) more)"
    printf 'briefs  not run yet: %s\n' "$joined"
  fi
  return 0
}
