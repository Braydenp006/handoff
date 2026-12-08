#!/usr/bin/env bash
# status.sh — `handoff status`: the one JSON object every view renders
#
# Sourced by bin/handoff; defines functions only, runs nothing.

# An ISO UTC stamp as epoch seconds: GNU date first, then BSD's -j -f. A stamp
# neither can read is 0, which callers treat as unknown.
status_iso_epoch() {
  local iso="${1:-}" out=""
  [[ -n "$iso" ]] || { printf '0'; return; }
  out="$(date -u -d "$iso" +%s 2>/dev/null || true)"
  if [[ ! "$out" =~ ^[0-9]+$ ]]; then
    out="$(date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$iso" +%s 2>/dev/null || true)"
  fi
  [[ "$out" =~ ^[0-9]+$ ]] || out=0
  printf '%s' "$out"
}

# status: the shared interface every interface reads. The TUI must not
# reimplement any of this, so it asks for this object and shells out for actions.
cmd_status() {
  local json=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --json)
      json=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "error: status takes --json and --help only (got: $1)" >&2
      exit 3
      ;;
    esac
  done

  local repo="" cfg="" cfg_exists=false cfg_valid=false
  repo="$(git rev-parse --show-toplevel 2>/dev/null || true)"
  if [[ -n "$repo" ]]; then
    cfg="$repo/.handoff.json"
    [[ -f "$cfg" ]] && cfg_exists=true
    [[ "$cfg_exists" == true ]] && jq -e . "$cfg" >/dev/null 2>&1 && cfg_valid=true
  else
    # No repository: the interface shows and edits the machine defaults.
    cfg="$USER_CONFIG"
    cfg_exists=true # a missing machine file reads as {}; the first edit creates it
    [[ ! -f "$cfg" ]] || jq -e . "$cfg" >/dev/null 2>&1 && cfg_valid=true
  fi

  # The facts a run would use: the repo file with the machine file underneath it.
  local cfg_read
  cfg_read="$(cfg_merged "$cfg")"

  # Workers: one row per adapter on disk, plus whatever the config says about it.
  local wdir="$SHARE_DIR/workers" wt="" meta="" workers_tsv="" f name
  for f in "$wdir"/*.sh; do
    [[ -f "$f" ]] || continue
    name="$(basename "$f" .sh)"
    meta="$(source "$f" >/dev/null 2>&1; printf '%s\x1f%s\x1f%s\x1f%s\x1f%s' \
      "${adapter_provider:-}" "${adapter_resume_flag:-}" "${adapter_ready:-1}" "${adapter_raw:-}" "${adapter_effort_flag:-}")"
    local provider="" resume="" ready="1" raw="" effort="" cmd_line="" cfg_cmd=""
    local configured=false model="" used=false models=""
    IFS=$'\x1f' read -r provider resume ready raw effort <<<"$meta"
    if [[ "$cfg_valid" == true ]]; then
      cfg_cmd="$(jq -r --arg w "$name" '.workers[$w].command // empty' "$cfg_read")"
      model="$(jq -r --arg w "$name" \
        '.workers[$w].default // .workers[$w].model // empty' "$cfg_read")"
      # The set this worker may be run on, so a screen can offer a switch instead
      # of asking anyone to remember an id.
      models="$(jq -r --arg w "$name" '((.workers[$w].models // []) | join(","))' "$cfg_read")"
      [[ "$(jq -r --arg w "$name" '.workers | has($w)' "$cfg_read" 2>/dev/null)" == "true" ]] && configured=true
    fi
    [[ -n "$cfg_cmd" ]] && cmd_line="$cfg_cmd" || cmd_line="$name"
    used=false
    command -v "$cmd_line" >/dev/null 2>&1 && used=true
    # The TUI writes config through `handoff config`, so it needs to see the two
    # facts that decide what a run will do: a disabled worker, and which one is
    # the default.
    local enabled=true is_default=false dw
    if [[ "$cfg_valid" == true ]]; then
      [[ "$(jq -r --arg w "$name" 'if .workers[$w].enabled == false then "false" else "true" end' "$cfg_read")" == "false" ]] && enabled=false
      dw="$(jq -r '.default_worker // empty' "$cfg_read")"
      [[ "$dw" == "$name" ]] && is_default=true
    fi
    workers_tsv+="$name"$'\x1f'"$provider"$'\x1f'"$cmd_line"$'\x1f'"$used"$'\x1f'"$ready"$'\x1f'"$model"$'\x1f'"$resume"$'\x1f'"$raw"$'\x1f'"$effort"$'\x1f'"$configured"$'\x1f'"$enabled"$'\x1f'"$is_default"$'\x1f'"$models"$'\n'
  done

  # Git: the branch the user is on, and every handoff worktree and how clean it is.
  local git_json='{"branch":null,"head":null,"dirty":false,"worktrees":[]}'
  if [[ -n "$repo" ]]; then
    local branch head dirty wts="" line wtpath wtbranch
    branch="$(git -C "$repo" branch --show-current 2>/dev/null || true)"
    head="$(git -C "$repo" rev-parse --short HEAD 2>/dev/null || true)"
    dirty=false
    [[ -n "$(git -C "$repo" status --porcelain -uno 2>/dev/null)" ]] && dirty=true
    while IFS= read -r line; do
      case "$line" in
      "worktree "*)
        wtpath="${line#worktree }"
        ;;
      "branch "*)
        wtbranch="${line#branch refs/heads/}"
        if [[ "$wtpath" == "$repo/.handoff/worktrees/"* ]]; then
          local wtd=false
          [[ -n "$(git -C "$wtpath" status --porcelain 2>/dev/null)" ]] && wtd=true
          wts+="${wtpath#"$repo"/}"$'\t'"$wtbranch"$'\t'"$wtd"$'\n'
        fi
        wtpath=""
        wtbranch=""
        ;;
      esac
    done < <(git -C "$repo" worktree list --porcelain 2>/dev/null)
    git_json="$(jq -n --arg branch "$branch" --arg head "$head" --argjson dirty "$dirty" \
      --argjson wts "$(printf '%s' "$wts" | jq -Rn '
        [inputs | select(length > 0) | split("\t")
         | {path: .[0], branch: .[1], dirty: (.[2] == "true")}]')" \
      '{branch: (if $branch == "" then null else $branch end),
        head: (if $head == "" then null else $head end), dirty: $dirty, worktrees: $wts}')"
  fi

  # Reuse the aggregators instead of recomputing their numbers here. They do not
  # depend on each other and are most of status's time, so they run side by side.
  #   usage_global: every repo's runs, from the machine ledger: what the views
  #     show outside a repo, and the pool Models and its recommendations read.
  #   doctor: recomputed on purpose, since its answer depends on this repo.
  #   quota --cached: a display must never wait on a provider; `quota --live` (or
  #     the TUI's own timer) is what spends the request.
  local usage='null' usage_global diagnostics quota par
  par="$(mktemp -d)"
  if [[ -n "$repo" && -f "$repo/.handoff/usage.csv" ]]; then
    (cd "$repo" && "$BIN_DIR/handoff-report" --json 2>/dev/null || printf 'null') >"$par/usage" &
  fi
  "$BIN_DIR/handoff-report" --global --json >"$par/global" 2>/dev/null &
  "$BIN_DIR/handoff" doctor --json >"$par/doctor" 2>/dev/null &
  "$BIN_DIR/handoff" quota --json --cached >"$par/quota" 2>/dev/null &
  wait
  [[ -f "$par/usage" ]] && usage="$(<"$par/usage")"
  usage_global="$(<"$par/global")"
  diagnostics="$(<"$par/doctor")"
  quota="$(<"$par/quota")"
  rm -rf "$par"
  [[ -n "$usage" ]] || usage='null'
  [[ -n "$usage_global" ]] || usage_global='null'
  [[ -n "$diagnostics" ]] || diagnostics='null'
  [[ -n "$quota" ]] || quota='null'

  local config_json='null'
  if [[ "$cfg_valid" == true ]]; then
    config_json="$(jq -c '{path: "'"$cfg"'", exists: true, valid: true,
      default_worker: (.default_worker // null), branch_prefix: (.branch_prefix // "handoff/"),
      continue_rounds: (.continue.rounds // 0), continue_budget: (.continue.budget // null),
      timeouts: {worker: (.timeouts.worker // null), accept: (.timeouts.accept // null)},
      forbidden: (.forbidden // []),
      forbidden_count: ((.forbidden // []) | length),
      refuse_if_exists: (.refuse_if_exists // []),
      vibe_slim: (.workers.vibe.slim // false),
      routing: (.routing // {})}' "$cfg_read")"
    # Each model's own limit, merged repo-over-machine like everything else.
    config_json="$(jq -c --argjson m "$(jq -c '.timeouts.models // {}' "$cfg_read" 2>/dev/null || echo '{}')" \
      '.timeouts.models = $m' <<<"$config_json")"
  elif [[ "$cfg_exists" == true ]]; then
    config_json="$(jq -nc --arg p "$cfg" '{path: $p, exists: true, valid: false}')"
  else
    config_json="$(jq -nc --arg p "${cfg:-}" '{path: $p, exists: false, valid: false}')"
  fi

  # Setup: whether the wizard has been through this machine once, and what is
  # still missing. The interface reads it and says what is absent instead of
  # implying a finished setup (§5: resumable, and it must be visible).
  local setup_at="" setup_needs=""
  if [[ -f "$USER_CONFIG" ]]; then
    setup_at="$(jq -r '.setup.completed_at // empty' "$USER_CONFIG" 2>/dev/null || true)"
    if [[ "$(jq -r '((.credits // {}) | length) > 0' "$USER_CONFIG" 2>/dev/null || true)" != "true" ]]; then
      setup_needs+="no allowance typed yet (credits.*)"$'\n'
    fi
  else
    setup_needs+="this machine has no config yet: handoff init"$'\n'
  fi
  if [[ -n "$repo" && "$cfg_exists" != true ]]; then
    setup_needs+="this repo has no .handoff.json: handoff init"$'\n'
  fi
  local installed_n=0
  installed_n="$(printf '%s' "$workers_tsv" |
    awk -F$'\x1f' '$4 == "true" { n++ } END { print n + 0 }')"
  [[ "${installed_n:-0}" -gt 0 ]] || setup_needs+="no worker CLI on PATH"$'\n'
  local setup_json
  setup_json="$(jq -nc --arg at "$setup_at" --arg needs "$setup_needs" '{
    completed_at: (if $at == "" then null else $at end),
    completed: ($at != ""),
    needs: ($needs | split("\n") | map(select(length > 0)))}')"

  # The display currency and the models that have a typed price: the two facts a
  # screen needs to say what a figure is in, and what still has no price at all.
  local currency_json='{"code":"USD","per_usd":null,"rate_at":null}'
  local prices_json='{"priced":0,"used":[]}'
  if [[ -f "$USER_CONFIG" ]]; then
    currency_json="$(jq -c '{code: (.currency.code // "USD"),
      per_usd: (.currency.per_usd // null), rate_at: (.currency.rate_at // null)}' \
      "$USER_CONFIG" 2>/dev/null || printf '%s' "$currency_json")"
    prices_json="$(jq -c '{priced: ((.prices // {}) | length),
      used: [(.prices // {}) | keys[]]}' "$USER_CONFIG" 2>/dev/null || printf '%s' "$prices_json")"
  fi

  local version
  version="$(jq -r '.version // "unknown"' "$SHARE_DIR/../.claude-plugin/plugin.json" 2>/dev/null || true)"
  [[ -n "$version" && "$version" != "null" ]] || version="unknown"

  # Runs in progress: every .handoff/runs/*/state.json whose pid is alive. A run
  # that died leaves its last stage behind, so a dead pid is skipped rather than
  # listed as running; elapsed_s is the age of the run, not of its stage.
  local running_tsv="" state_file r_pid r_worker r_model r_branch r_stage r_round
  local r_started r_elapsed r_now r_title r_brief r_tokens r_steps r_live
  r_now="$(date +%s)"
  if [[ -n "$repo" ]]; then
    for state_file in "$repo"/.handoff/runs/*/state.json; do
      [[ -f "$state_file" ]] || continue
      IFS=$'\x1f' read -r r_pid r_worker r_model r_branch r_stage r_round r_started \
        r_title r_brief r_tokens r_steps < <(
        jq -r '"\(.pid // 0)\u001f\(.worker // "")\u001f\(.model // "")\u001f\(.branch // "")\u001f\(.stage // "")\u001f\(.round // 0)\u001f\(.started // 0)\u001f\(.title // "")\u001f\(.brief // "")\u001f\(.tokens // 0)\u001f\(.steps // 0)"' \
          "$state_file" 2>/dev/null) || continue
      [[ "$r_pid" =~ ^[0-9]+$ ]] || continue
      kill -0 "$r_pid" 2>/dev/null || continue
      r_elapsed=0
      if [[ "$r_started" =~ ^[0-9]+$ ]]; then r_elapsed=$((r_now - r_started)); fi
      [[ "$r_elapsed" -ge 0 ]] || r_elapsed=0
      [[ "$r_tokens" =~ ^[0-9]+$ ]] || r_tokens=0
      [[ "$r_steps" =~ ^[0-9]+$ ]] || r_steps=0
      # While a run goes, its own session journal has one record per step, and
      # the running sum of its usage is what the run will report when it ends.
      r_live=false
      if compgen -G "${state_file%/state.json}/vibe-out/session/journal/*.jsonl" >/dev/null; then
        local live_tokens live_steps
        live_tokens="$(cat "${state_file%/state.json}"/vibe-out/session/journal/*.jsonl 2>/dev/null \
          | jq -r 'select(.type == "action_result") | .payload.result.result.usage.total_tokens // empty' 2>/dev/null \
          | awk '{ s += $1 } END { printf "%d", s + 0 }')"
        live_steps="$(cat "${state_file%/state.json}"/vibe-out/session/journal/*.jsonl 2>/dev/null \
          | jq -r 'select(.type == "action_result") | "step"' 2>/dev/null | wc -l)"
        [[ "$live_tokens" =~ ^[0-9]+$ ]] || live_tokens=0
        [[ "$live_steps" =~ ^[0-9]+$ ]] || live_steps=0
        r_tokens="$live_tokens"
        r_steps="$live_steps"
        r_live=true
      fi
      running_tsv+="${state_file%/state.json}"$'\x1f'"$r_pid"$'\x1f'"$r_worker"$'\x1f'"$r_model"$'\x1f'"$r_branch"$'\x1f'"$r_stage"$'\x1f'"$r_round"$'\x1f'"$r_elapsed"$'\x1f'"$r_title"$'\x1f'"$r_brief"$'\x1f'"$r_tokens"$'\x1f'"$r_steps"$'\x1f'"$r_live"$'\n'
    done
  fi
  local running
  running="$(printf '%s' "$running_tsv" | jq -Rn '
    [inputs | select(length > 0) | split("\u001f")
     | {run: (.[0] | split("/") | last), pid: (.[1] | tonumber),
        worker: .[2], model: .[3], branch: .[4], stage: .[5],
        round: (.[6] | tonumber), elapsed_s: (.[7] | tonumber),
        title: (.[8] // ""), brief: (.[9] // ""),
        tokens: ((.[10] // "0") | tonumber? // 0),
        steps: ((.[11] // "0") | tonumber? // 0),
        live: (.[12] == "true")}]')"

  # Suite sweeps: one dir per sweep in the machine state dir, holding a
  # suite.running marker while it goes and a suite.json once it ends. A marker
  # whose pid is dead is skipped, and only a finish from the last hour is still
  # news; at most three are listed, the live ones first, then the most recent.
  local sweeps_tsv="" suites_dir="" sdir s_id s_pid s_total s_started s_suite
  local s_rows s_elapsed s_iso_start s_iso_end s_end s_begin
  suites_dir="${XDG_STATE_HOME:-$HOME/.local/state}/handoff/suites"
  if [[ -d "$suites_dir" ]]; then
    for sdir in "$suites_dir"/*/; do
      [[ -d "$sdir" ]] || continue
      sdir="${sdir%/}"
      s_id="$(basename "$sdir")"
      # done = the finished samples under the sweep: one data row each.
      s_rows=0
      if compgen -G "$sdir/*/.handoff/usage.csv" >/dev/null; then
        s_rows="$(awk 'FNR > 1 { n++ } END { print n + 0 }' \
          "$sdir"/*/.handoff/usage.csv 2>/dev/null || true)"
      fi
      [[ "$s_rows" =~ ^[0-9]+$ ]] || s_rows=0
      s_pid=0 s_total=0 s_started=0 s_suite=""
      if [[ -f "$sdir/suite.running" ]]; then
        IFS=$'\x1f' read -r s_pid s_total s_started s_suite < <(
          jq -r '"\(.pid // 0)\u001f\(.total // 0)\u001f\(.started // 0)\u001f\(.suite // "")"' \
            "$sdir/suite.running" 2>/dev/null) || true
        if [[ "$s_pid" =~ ^[0-9]+$ ]] && kill -0 "$s_pid" 2>/dev/null; then
          [[ "$s_total" =~ ^[0-9]+$ ]] || s_total=0
          s_elapsed=0
          if [[ "$s_started" =~ ^[0-9]+$ ]]; then s_elapsed=$((r_now - s_started)); fi
          [[ "$s_elapsed" -ge 0 ]] || s_elapsed=0
          sweeps_tsv+="$s_started"$'\x1f'"$s_id"$'\x1f'"$s_suite"$'\x1f'running$'\x1f'"$s_rows"$'\x1f'"$s_total"$'\x1f'"$s_elapsed"$'\n'
          continue
        fi
      fi
      [[ -f "$sdir/suite.json" ]] || continue
      IFS=$'\x1f' read -r s_suite s_iso_start s_iso_end < <(
        jq -r '"\(.suite // "")\u001f\(.started_at // "")\u001f\(.finished_at // "")"' \
          "$sdir/suite.json" 2>/dev/null) || true
      s_end="$(status_iso_epoch "$s_iso_end")"
      [[ "$s_end" -gt 0 ]] || continue
      [[ $((r_now - s_end)) -le 3600 ]] || continue
      s_begin="$(status_iso_epoch "$s_iso_start")"
      s_elapsed=$((s_end - s_begin))
      [[ "$s_elapsed" -ge 0 ]] || s_elapsed=0
      sweeps_tsv+="$s_end"$'\x1f'"$s_id"$'\x1f'"$s_suite"$'\x1f'done$'\x1f'"$s_rows"$'\x1f'"$s_rows"$'\x1f'"$s_elapsed"$'\n'
    done
  fi
  local sweeps
  sweeps="$(printf '%s' "$sweeps_tsv" | jq -Rn '
    [inputs | select(length > 0) | split("\u001f")
     | {k: ((.[0] // "0") | tonumber? // 0), id: .[1], suite: (.[2] // ""),
        state: .[3], done: ((.[4] // "0") | tonumber? // 0),
        total: ((.[5] // "0") | tonumber? // 0),
        elapsed_s: ((.[6] // "0") | tonumber? // 0)}]
    | sort_by([(if .state == "running" then 0 else 1 end), -.k])
    | .[0:3] | map(del(.k))')"
  [[ -n "$sweeps" ]] || sweeps='[]'

  # Whether the plugin's SessionStart hook tells Claude to plan and delegate.
  # A machine setting, on unless it was turned off.
  # The interface's colour theme, a machine setting; "default" when unset.
  local theme
  theme="$(jq -r '.ui.theme // "default"' "$USER_CONFIG" 2>/dev/null || true)"
  [[ -n "$theme" ]] || theme=default
  local background
  background="$(jq -r '.ui.background // "theme"' "$USER_CONFIG" 2>/dev/null || true)"
  [[ -n "$background" ]] || background=theme
  local session_hint=true
  if jq -e '.session.hint == false' "$USER_CONFIG" >/dev/null 2>&1; then
    session_hint=false
  fi

  local doc
  doc="$(jq -n \
    --arg version "$version" --arg repo "$repo" \
    --argjson config "$config_json" --argjson git "$git_json" \
    --argjson usage "$usage" --argjson usage_global "$usage_global" --argjson diagnostics "$diagnostics" \
    --argjson quota "$quota" --argjson setup "$setup_json" \
    --argjson currency "$currency_json" --argjson prices "$prices_json" \
    --argjson running "$running" --argjson sweeps "$sweeps" \
    --argjson session_hint "$session_hint" \
    --arg theme "$theme" --arg background "$background" \
    --argjson workers "$(printf '%s' "$workers_tsv" | jq -Rn '
      [inputs | select(length > 0) | split("\u001f")
       | {name: .[0], provider: (.[1] // ""), command: .[2], installed: (.[3] == "true"),
          ready: (.[4] != "0"), default_model: (.[5] // ""), resume: (.[6] // ""),
          raw: (.[7] // ""), effort: (.[8] // ""), configured: (.[9] == "true"),
          enabled: (.[10] != "false"), default: (.[11] == "true"),
          models: ((.[12] // "") | split(",") | map(select(length > 0)))}]')" \
    '{version: $version,
      repo: (if $repo == "" then null else $repo end),
      config: $config, workers: $workers, git: $git,
      usage: $usage, usage_global: $usage_global, quota: $quota, diagnostics: $diagnostics, setup: $setup,
      currency: $currency, prices: $prices, running: $running, sweeps: $sweeps,
      session_hint: $session_hint, theme: $theme, background: $background}')"

  if [[ "$json" -eq 1 ]]; then
    printf '%s\n' "$doc"
    return 0
  fi

  # Prose: the same facts for a human or a shell script without jq gymnastics.
  jq -r '
    "handoff \(.version)",
    "repo:    \(.repo // "<not a git repository>")",
    "config:  \(.config.path // "-") \(if .config.valid then "valid" elif .config.exists then "INVALID" else "missing (handoff init)" end)",
    "branch:  \(.git.branch // "-") \(if .git.dirty then "(uncommitted work)" else "" end)",
    "worktrees: \(.git.worktrees | length) (\(.git.worktrees | map(select(.dirty)) | length) with uncommitted work)",
    "workers: \(.workers | map(select(.installed)) | map(.name) | join(" ") // "")",
    (if .usage == null then "usage:   no runs yet"
     else "usage:   \(.usage.totals.runs) run(s), \(.usage.totals.pass_rate)% passed\(if .usage.cost.known then ", cost " + (.usage.cost.total | tostring) else ", cost not reported" end)" end),
    (if .diagnostics == null then "doctor:  not run"
     else "doctor:  \(.diagnostics.passed) passed, \(.diagnostics.failed) failed, \(.diagnostics.warnings) warning(s)" end),
    "setup:   \(if .setup.completed then "done \(.setup.completed_at)" else "not finished (handoff init)" end)",
    (.setup.needs[]? | "         - \(.)")
  ' <<<"$doc"
}
