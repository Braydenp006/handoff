#!/usr/bin/env bash
# doctor.sh — `handoff doctor`: everything a run assumes, in one pass
#
# Sourced by bin/handoff; defines functions only, runs nothing.

# doctor: every precondition a run assumes, checked in one pass. A missing jq or
# an un-ignored .handoff/ should cost a second here, not a worker run.
# Required checks fail the command; warnings (a present refuse_if_exists path,
# an over-wide reading list) only print.
cmd_doctor() {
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
      echo "error: doctor takes --json and --help only (got: $1)" >&2
      exit 3
      ;;
    esac
  done

  local -a NAMES=() STATUS=() DETAIL=()
  local passes=0 fails=0 warns=0
  record() { # record <ok|fail|warn> <name> <detail>
    STATUS+=("$1")
    NAMES+=("$2")
    DETAIL+=("$3")
    case "$1" in
    ok) passes=$((passes + 1)) ;;
    fail) fails=$((fails + 1)) ;;
    warn) warns=$((warns + 1)) ;;
    esac
  }

  if command -v git >/dev/null 2>&1; then
    record ok "git" "$(git --version | sed 's/^git version //')"
  else
    record fail "git" "not on PATH"
  fi
  if command -v jq >/dev/null 2>&1; then
    record ok "jq" "$(jq --version 2>/dev/null)"
  else
    record fail "jq" "not on PATH; every handoff run needs it"
  fi
  # timeout is the only brake that holds on a hung worker, and the share hash is
  # how a worker that edits the harness gets caught.
  if command -v timeout >/dev/null 2>&1; then
    record ok "timeout" "$(timeout --version 2>/dev/null | head -1 | sed 's/^timeout //')"
  else
    record fail "timeout" "not on PATH (GNU coreutils); the worker could hang forever"
  fi
  if command -v sha256sum >/dev/null 2>&1; then
    record ok "sha256sum" "share/ is hashed before and after each run"
  else
    record warn "sha256sum" "missing; a worker that edits share/ would go unnoticed"
  fi

  local repo=""
  if repo="$(git rev-parse --show-toplevel 2>/dev/null)" && [[ -n "$repo" ]]; then
    record ok "repository" "$repo"
    if git -C "$repo" rev-parse --verify -q HEAD >/dev/null 2>&1; then
      record ok "first commit" "$(git -C "$repo" rev-parse --short HEAD)"
    else
      record fail "first commit" "no commits yet; the branch snapshot needs one"
    fi
  else
    repo=""
    record fail "repository" "not inside a git repository"
  fi

  local cfgfile="$repo/.handoff.json"
  local cfg_ok=0
  local cfg_read=""
  if [[ -n "$repo" ]]; then
    if [[ -f "$cfgfile" ]]; then
      record ok "config" "$cfgfile"
      if jq -e . "$cfgfile" >/dev/null 2>&1; then
        cfg_ok=1
        record ok "config json" "valid"
      else
        record fail "config json" "$cfgfile is not valid JSON"
      fi
      # The machine file is the base a run reads under the repo file, so it is
      # worth a check of its own: a typo there is otherwise silent.
      if [[ -f "$USER_CONFIG" ]]; then
        if jq -e . "$USER_CONFIG" >/dev/null 2>&1; then
          record ok "machine config" "$USER_CONFIG"
        else
          record warn "machine config" "$USER_CONFIG is not valid JSON; ignored"
        fi
      fi
      cfg_read="$(cfg_merged "$cfgfile")"
    else
      record fail "config" "missing; run: handoff init"
    fi
  fi

  if [[ "$cfg_ok" -eq 1 ]]; then
    local dw wcmd rounds card aenv n bad
    local wdir="$SHARE_DIR/workers" wnames=""
    wnames="$(cd "$wdir" 2>/dev/null && ls *.sh 2>/dev/null | sed 's/[.]sh$//' | paste -sd' ')"
    if [[ -n "$wnames" ]]; then
      record ok "adapters" "$wnames"
    else
      record fail "adapters" "no worker adapters in $wdir"
    fi

    dw="$(jq -r '.default_worker // empty' "$cfg_read")"
    if [[ "$dw" =~ ^[a-z0-9_-]+$ && -f "$wdir/$dw.sh" ]]; then
      record ok "default_worker" "$dw"
    else
      record fail "default_worker" "must name an adapter in $wdir (found: ${dw:-<empty>})"
    fi

    if [[ -n "$dw" ]] && [[ "$(jq -r --arg w "$dw" 'if .workers[$w].enabled == false then "false" else "true" end' "$cfg_read")" == "false" ]]; then
      record warn "worker: $dw" "disabled in the config; a run refuses it (handoff config enable $dw)"
    fi

    # The model key: `default` names the model a run picks, `models` is the set it
    # may pick from. `model` is the old spelling and still read, so an existing
    # config is not broken - but say so once, because everything now writes the
    # new name.
    local legacy bad_ids adrift
    legacy="$(jq -r '[(.workers // {}) | to_entries[]
      | select(.value.model != null) | .key] | join(" ")' "$cfg_read")"
    if [[ -n "$legacy" ]]; then
      record warn "model key" \
        "workers.$legacy.model is the old name for the default model; set workers.<name>.default to move it"
    fi
    bad_ids="$(jq -r '[(.workers // {}) | to_entries[]
      | select((.value.models != null)
               and (((.value.models | type) != "array")
                    or ((.value.models | map(type) | any(. != "string")))))
      | .key] | join(" ")' "$cfg_read")"
    if [[ -n "$bad_ids" ]]; then
      record fail "model set" "workers.$bad_ids.models must be a list of model ids"
    else
      # A model that is not in the configured set is allowed - a CLI may accept
      # ids it will not list - but then nothing else here can check it, so it is
      # a warning and never a quiet assumption.
      adrift="$(jq -r '[(.workers // {}) | to_entries[]
        | select((.value.models // []) | length > 0)
        | select((.value.default // .value.model // "") as $d
                 | ($d != "") and ((.value.models | index($d)) == null))
        | .key] | join(" ")' "$cfg_read")"
      if [[ -n "$adrift" ]]; then
        record warn "model default" \
          "workers.$adrift.default is not in its .models list (custom, so unverified)"
      fi
    fi

    wcmd=""
    if [[ -n "$dw" ]]; then
      wcmd="$(jq -r --arg w "$dw" '.workers[$w].command // empty' "$cfg_read")"
      wcmd="${wcmd:-$dw}"
      if command -v "$wcmd" >/dev/null 2>&1; then
        record ok "worker: $dw" "$(command -v "$wcmd")"
      else
        record fail "worker: $dw" "$wcmd is not on PATH"
        wcmd=""
      fi
    fi

    case "${HANDOFF_SANDBOX:-auto}" in
    off) record warn "sandbox" "off (HANDOFF_SANDBOX=off): workers can write anywhere you can" ;;
    *)
      if sandbox_usable; then
        record ok "sandbox" "bubblewrap works; workers can only write their worktree"
      elif [[ "${HANDOFF_SANDBOX:-auto}" == on ]]; then
        record fail "sandbox" "HANDOFF_SANDBOX=on but bubblewrap (bwrap) cannot run here"
      else
        record warn "sandbox" "bubblewrap (bwrap) is missing or cannot run, so workers run unsandboxed; install bubblewrap"
      fi
      ;;
    esac

    # --continue-rounds only works if the worker can resume a session, so check
    # for the flag rather than trusting the promise. Copilot has no resume path.
    # An adapter that is still a template must not look installed. Resolve the
    # same file a run would use, including a repo-local one under opt-in.
    local adfile="$wdir/$dw.sh"
    if [[ "${HANDOFF_ALLOW_REPO_WORKERS:-0}" == "1" && -f "$repo/.handoff/workers/$dw.sh" ]]; then
      adfile="$repo/.handoff/workers/$dw.sh"
      record ok "repo adapter" "${adfile#"$repo"/} (HANDOFF_ALLOW_REPO_WORKERS=1)"
    fi
    if [[ -f "$adfile" ]]; then
      if [[ "$(source "$adfile" >/dev/null 2>&1; printf '%s' "${adapter_ready:-1}")" != "1" ]]; then
        record warn "$dw adapter" "still a template; edit it before running"
      fi
    fi

    rounds="$(jq -r '.continue.rounds // 0' "$cfg_read")"
    if [[ "$rounds" =~ ^[0-9]+$ ]] && [[ "$rounds" -gt 0 ]]; then
      local flag="" help=""
      if [[ -f "$wdir/$dw.sh" ]]; then
        # adapter_help names the subcommand whose help page lists the resume
        # token: codex resumes with a subcommand, not a flag.
        help="$(source "$adfile" >/dev/null 2>&1; printf '%s' "${adapter_help:-}")"
        flag="$(source "$adfile" >/dev/null 2>&1; printf '%s' "${adapter_resume_flag:-}")"
      fi
      if [[ "$rounds" -gt 9 ]]; then
        record fail "continue rounds" "must be 0 to 9 (found $rounds)"
      elif [[ -z "$flag" ]]; then
        record fail "continue rounds" "the $dw adapter has no resume token; set continue.rounds to 0"
      elif [[ -n "$wcmd" ]] &&
        ! timeout 10 "$wcmd" ${help:+$help} --help 2>/dev/null | grep -q -- "$flag"; then
        record fail "continue rounds" "$wcmd ${help:+$help }--help does not mention $flag"
      else
        record ok "continue rounds" "$rounds round(s); $dw resumes with $flag"
      fi
    fi

    # Numbers the script validates by hand on every run. Catch them here once.
    bad=""
    local path val
    for path in .timeouts.worker .timeouts.accept .continue.rounds .continue.budget \
      .warnings.files .warnings.cache_read_tokens .preflight.max_lines \
      .preflight.max_read_only .workers.vibe.max_turns .workers.vibe.max_tokens; do
      val="$(jq -r "$path // empty" "$cfg_read")"
      [[ -z "$val" || "$val" =~ ^[0-9]+$ ]] || bad+=" $path=$val"
    done
    val="$(jq -r '.workers.vibe.max_price // empty' "$cfg_read")"
    [[ -z "$val" || "$val" =~ ^[0-9]+([.][0-9]+)?$ ]] || bad+=" .workers.vibe.max_price=$val"
    if [[ -z "$bad" ]]; then
      record ok "numeric settings" "timeouts, continue, warnings, preflight"
    else
      record fail "numeric settings" "not a whole number:$bad"
    fi

    # Slim hands vibe four tools and a short prompt per step, which is the
    # cheap way to run it; the default passes Vibe's own long prompt and every
    # tool, so say once what to set.
    if [[ -n "$(jq -r '.workers.vibe // empty' "$cfg_read")" ]]; then
      if [[ "$(jq -r '.workers.vibe.slim // false' "$cfg_read")" == "true" ]]; then
        record ok "vibe slim" "on: four tools and a short prompt per step"
      else
        record warn "vibe slim" "off; recommended: handoff config --user set workers.vibe.slim true"
      fi
    fi

    aenv="$(jq -r '.allow_refuse_env // "HANDOFF_ALLOW_NOTES"' "$cfgfile")"
    if [[ "$aenv" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
      record ok "allow_refuse_env" "$aenv"
    else
      record fail "allow_refuse_env" "$aenv is not a variable name"
    fi

    # The display rate: a code with no rate leaves every amount in USD, which is
    # more confusing than saying so. A fetched rate ages; a typed one is yours,
    # so only the age is worth a word.
    local cur_code cur_rate cur_at cur_src age_d
    cur_code="USD"
    cur_rate=""
    cur_at=""
    cur_src=""
    if [[ -f "$USER_CONFIG" ]]; then
      cur_code="$(jq -r '.currency.code // "USD"' "$USER_CONFIG" 2>/dev/null || printf 'USD')"
      cur_rate="$(jq -r '.currency.per_usd // empty' "$USER_CONFIG" 2>/dev/null || true)"
      cur_at="$(jq -r '.currency.rate_at // empty' "$USER_CONFIG" 2>/dev/null || true)"
      cur_src="$(jq -r '.currency.source // empty' "$USER_CONFIG" 2>/dev/null || true)"
    fi
    if [[ "$cur_code" == "USD" ]]; then
      record ok "currency" "prices in USD"
    elif [[ -z "$cur_rate" ]]; then
      record warn "currency" "$cur_code is the display currency but no rate is set; amounts stay in USD (handoff currency)"
    else
      age_d=""
      if [[ -n "$cur_at" ]]; then
        age_d="$(($(date -u +%s) - $(date -u -d "$cur_at" +%s 2>/dev/null || date -u +%s)))"
        age_d=$((age_d / 86400))
      fi
      if [[ -n "$age_d" && "$age_d" -gt 30 ]]; then
        record warn "currency" "1 USD = $cur_rate $cur_code${cur_src:+ ($cur_src)}, $age_d days old (handoff currency --refresh)"
      else
        record ok "currency" "1 USD = $cur_rate $cur_code${cur_src:+ ($cur_src)}"
      fi
    fi

    local -a forbidden=() refuse=()
    mapfile -t forbidden < <(jq -r '.forbidden[]? // empty' "$cfgfile")
    if [[ ${#forbidden[@]} -eq 0 ]]; then
      record warn "forbidden" "empty; no path is protected from the worker"
    else
      record ok "forbidden" "${#forbidden[@]} path(s)"
      local -a gone=()
      local p
      for p in "${forbidden[@]}"; do [[ -e "$repo/$p" ]] || gone+=("$p"); done
      if [[ ${#gone[@]} -gt 0 ]]; then
        record warn "forbidden paths" "not in the tree: ${gone[*]:0:3}"
      fi
    fi

    mapfile -t refuse < <(jq -r '.refuse_if_exists[]? // empty' "$cfgfile")
    local -a present=()
    local p
    for p in "${refuse[@]}"; do [[ -e "$repo/$p" ]] && present+=("$p"); done
    if [[ ${#present[@]} -gt 0 ]]; then
      if [[ "${!aenv:-0}" == "1" ]]; then
        record ok "refuse_if_exists" "${present[*]} present, allowed by $aenv"
      else
        record warn "refuse_if_exists" "${present[*]} present; a run refuses until moved"
      fi
    fi

    card="$(jq -r '.worker_card // empty' "$cfgfile")"
    if [[ -n "$card" && "$card" != /* ]]; then card="$repo/$card"; fi
    [[ -n "$card" ]] || card="$SHARE_DIR/worker-card.md"
    if [[ -f "$card" ]]; then
      record ok "worker card" "$card"
    else
      record fail "worker card" "$card is missing"
    fi
  fi

  # Quota is a reporting surface, never a precondition for a run, so this check
  # records rather than judges: it says which workers can show an allowance.
  # --cached, deliberately: doctor is a check, and a check that spends a second
  # of provider latency is a check people stop running. The reading is the one
  # already in the cache, with its age attached.
  local quota_doc="" quota_have=0 quota_all=0 quota_mode="local"
  quota_doc="$("$BIN_DIR/handoff" quota --json --cached 2>/dev/null || true)"
  if [[ -n "$quota_doc" ]]; then
    quota_have="$(printf '%s' "$quota_doc" | jq -r '[.workers[] | select(.available and (.meter | not))] | length' 2>/dev/null || echo 0)"
    quota_all="$(printf '%s' "$quota_doc" | jq -r '[.workers[] | select(.meter | not)] | length' 2>/dev/null || echo 0)"
    quota_mode="$(printf '%s' "$quota_doc" | jq -r '.mode // "local"' 2>/dev/null || echo local)"
    record ok "quota" "$quota_have of $quota_all worker(s) report an allowance ($quota_mode)"
  else
    record warn "quota" "handoff quota printed nothing"
  fi

  if [[ -f "$SHARE_DIR/report.schema.json" ]]; then
    record ok "report schema" "$SHARE_DIR"
  else
    record fail "report schema" "$SHARE_DIR/report.schema.json is missing"
  fi

  if [[ -d "$SHARE_DIR/hooks" ]]; then
    local -a unexec=()
    while IFS= read -r h; do unexec+=("$(basename "$h")"); done \
      < <(find "$SHARE_DIR/hooks" -maxdepth 1 -type f ! -perm -u+x 2>/dev/null)
    if [[ ${#unexec[@]} -eq 0 ]]; then
      record ok "hooks" "commit and push refused for the worker"
    else
      record fail "hooks" "not executable: ${unexec[*]}"
    fi
  else
    record fail "hooks" "$SHARE_DIR/hooks is missing"
  fi

  if [[ -n "$repo" ]]; then
    if git -C "$repo" check-ignore -q .handoff/; then
      record ok ".handoff ignored" "git ignores .handoff/"
    else
      record fail ".handoff ignored" "add .handoff/ to .gitignore"
    fi

    # Every run now gets its own worktree, so stale admin entries and missing
    # directories are the kind of thing that bites much later.
    local wtroot="$repo/.handoff/worktrees"
    if git -C "$repo" worktree list >/dev/null 2>&1; then
      local wtn=0 wtmissing=""
      wtn="$(git -C "$repo" worktree list --porcelain 2>/dev/null |
        sed -n 's/^worktree //p' | grep -cF "$wtroot/" || true)"
      while IFS= read -r p; do
        [[ -d "$p" ]] || wtmissing+=" $(basename "$p")"
      done < <(git -C "$repo" worktree list --porcelain 2>/dev/null |
        sed -n 's/^worktree //p' | grep -F "$wtroot/" || true)
      record ok "worktrees" "$wtn handoff worktree(s)"
      if [[ -n "$wtmissing" ]]; then
        record warn "worktrees" "missing directories:$wtmissing — run handoff prune"
      fi
    else
      record fail "worktrees" "git worktree is unavailable; upgrade git to 2.5 or later"
    fi

    # The report migrates this header on the next run; say so up front.
    local csv="$repo/.handoff/usage.csv"
    if [[ -f "$csv" ]]; then
      local old=""
      for n in cache_read_tokens steps rounds; do
        head -1 "$csv" | grep -q "$n" || old+=" $n"
      done
      if [[ -z "$old" ]]; then
        record ok "usage.csv" "15 columns"
      else
        record warn "usage.csv" "old header; the next run adds$old"
      fi
    fi
  fi

  if [[ "$json" -eq 1 ]]; then
    local checks ok_json
    checks="$(
      local i
      for i in "${!NAMES[@]}"; do
        printf '%s\t%s\t%s\n' "${STATUS[$i]}" "${NAMES[$i]}" "${DETAIL[$i]}"
      done | jq -Rn '[inputs | split("\t") as $p | {status: $p[0], name: $p[1], detail: ($p[2] // "")}]'
    )"
    ok_json="$([[ "$fails" -eq 0 ]] && echo true || echo false)"
    jq -n --argjson ok "$ok_json" --argjson passed "$passes" \
      --argjson failed "$fails" --argjson warnings "$warns" \
      --argjson checks "$checks" \
      '{ok: $ok, passed: $passed, failed: $failed, warnings: $warnings, checks: $checks}'
  else
    printf 'handoff doctor\n'
    local i mark
    for i in "${!NAMES[@]}"; do
      case "${STATUS[$i]}" in
      ok) mark="✓" ;;
      warn) mark="!" ;;
      *) mark="✗" ;;
      esac
      printf '  %s %-20s %s\n' "$mark" "${NAMES[$i]}" "${DETAIL[$i]}"
    done
    printf '\n%d passed, %d failed, %d warning(s)\n' "$passes" "$fails" "$warns"
    if [[ "$fails" -gt 0 ]]; then
      printf 'DOCTOR: FAILED\n'
    else
      printf 'DOCTOR: OK\n'
    fi
  fi
  [[ "$fails" -eq 0 ]]
}

# init: the two files a new repo needs, written once. It cannot know which
# paths are protected, so it protects only the config itself and says so.
