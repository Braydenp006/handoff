#!/usr/bin/env bash
# init.sh — `handoff init`: the setup wizard (§5), and the starter config
#
# Sourced by bin/handoff; defines functions only, runs nothing.

cmd_init() {
  local force=0 json=0 wizard=0 plain=0 finish=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --finish)
      finish=1
      shift
      ;;
    --force)
      force=1
      shift
      ;;
    --json)
      json=1
      shift
      ;;
    --wizard)
      wizard=1
      shift
      ;;
    --yes | --no-input)
      # The one-shot scaffold, on purpose: what a script and a first run in CI
      # both want.
      plain=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "error: init takes --wizard, --yes, --force, --json and --help only (got: $1)" >&2
      exit 3
      ;;
    esac
  done

  # An interactive `handoff init` *is* the wizard (§5). A pipe, a redirection or
  # a terminal-less run keeps the one-shot scaffold, so nothing that was
  # scriptable before now blocks on a question.
  if [[ "$finish" -eq 1 ]]; then
    init_finish "$json"
    return $?
  fi
  if [[ "$wizard" -eq 0 && "$plain" -eq 0 && -t 0 && -t 1 ]]; then
    wizard=1
  fi
  if [[ "$wizard" -eq 1 ]]; then
    init_wizard "$force" "$json"
    return $?
  fi
  init_scaffold "$force" "$json"
}

# init_scaffold: the two files a new repo needs, written once. It cannot know
# which paths are protected, so it protects only the config itself and says so.
# This is the non-interactive half of `handoff init`, unchanged, and the wizard
# calls it before it starts asking about paths.
init_scaffold() {
  local force="${1:-0}" json="${2:-0}"
  local repo
  repo="$(git rev-parse --show-toplevel 2>/dev/null)" || {
    echo "error: run handoff init inside a git repository" >&2
    return 3
  }

  local cfg="$repo/.handoff.json" gi="$repo/.gitignore"
  local -a created=() kept=()

  if [[ -f "$cfg" && "$force" -eq 0 ]]; then
    kept+=(".handoff.json exists; left it alone (--force replaces it)")
  else
    # Scaffold every adapter that ships here, so a new provider costs a new file
    # and nothing else. The default is the first adapter whose binary is on PATH.
    local w map="{}" picked="" f
    for f in "$SHARE_DIR"/workers/*.sh; do
      [[ -f "$f" ]] || continue
      w="$(basename "$f" .sh)"
      map="$(jq -c --arg w "$w" '. + {($w): {}}' <<<"$map")"
      if [[ -z "$picked" ]] && command -v "$w" >/dev/null 2>&1; then picked="$w"; fi
    done
    [[ -n "$picked" ]] || picked="agy"
    if jq -e '.vibe' <<<"$map" >/dev/null 2>&1; then
      map="$(jq -c '.vibe = {max_turns: 20, max_price: 0.5}' <<<"$map")"
    fi

    # The machine defaults (`handoff config` run outside any repo) seed the new
    # file, so a repo starts from your settings and changes only when you edit
    # it. quota, credits and models stay machine-only: they reach a run anyway.
    local seed='{}'
    if [[ -f "$USER_CONFIG" ]]; then
      seed="$(jq -c '{default_worker, workers, routing, timeouts, continue, warnings, preflight}
        | with_entries(select(.value != null))' "$USER_CONFIG" 2>/dev/null)" || seed='{}'
    fi

    local tmp="$cfg.tmp.$$"
    jq -n --arg dw "$picked" --argjson w "$map" --argjson seed "${seed:-"{}"}" '{
      forbidden: [".handoff.json"],
      refuse_if_exists: [".env"],
      allow_refuse_env: "HANDOFF_ALLOW_DATA",
      branch_prefix: "handoff/",
      default_worker: $dw,
      workers: $w,
      timeouts: {worker: 420, accept: 600},
      continue: {rounds: 0},
      warnings: {files: 25, cache_read_tokens: 1000000},
      preflight: {max_lines: 30, max_read_only: 12}
    } * $seed' >"$tmp"
    mv "$tmp" "$cfg"
    created+=(".handoff.json (default_worker: $(jq -r .default_worker "$cfg"))")
  fi

  if [[ -f "$gi" ]] && grep -qE '^[[:space:]]*\.handoff/?[[:space:]]*$' "$gi"; then
    kept+=(".gitignore already ignores .handoff/")
  else
    if [[ -f "$gi" && -s "$gi" && "$(tail -c1 "$gi" | wc -l)" -eq 0 ]]; then
      printf '\n' >>"$gi"
    fi
    printf '.handoff/\n' >>"$gi"
    created+=(".gitignore ignores .handoff/")
  fi

  mkdir -p "$repo/.handoff"

  if [[ "$json" -eq 1 ]]; then
    jq -n --arg repo "$repo" --arg config "$cfg" \
      --argjson created "$(json_lines "${created[@]}")" \
      --argjson kept "$(json_lines "${kept[@]}")" \
      '{repo: $repo, config: $config, created: $created, kept: $kept}'
  else
    printf 'handoff init\n'
    local line
    for line in "${created[@]}"; do printf '  wrote   %s\n' "$line"; done
    for line in "${kept[@]}"; do printf '  kept    %s\n' "$line"; done
    printf '\nnext:\n'
    printf '  1. add the code the worker must never touch to forbidden[] in .handoff.json\n'
    printf '  2. write a brief with Scope:, Read only:, Acceptance: (see examples/task.md)\n'
    printf '  3. handoff doctor        then   handoff .handoff/task.md\n'
    printf '\nworkers: one file per CLI in %s; drop a new one there to add a provider\n' \
      "${SHARE_DIR#$(dirname "$BIN_DIR")/}/workers"
    printf '\nmachine: the defaults every new repo starts from live in one file,\n'
    printf 'not in this repo: run handoff config outside a repo, or --user   (%s)\n' \
      "default_worker, workers.*, quota.*, credits.*"
  fi
  return 0
}

# --- the wizard --------------------------------------------------------------
# §5: one question at a time, resumable and idempotent. Every write goes through
# `handoff config`, which stays the only writer — an interface that edited the
# config itself would be a second source of truth (design principle 2). Every
# step reads the config before it asks, so a second run asks only what is still
# unanswered, and an interrupted run keeps everything already written.
#
# Credentials are never asked for and never stored: a worker keeps its own login,
# and the only secret-shaped thing here is the allowance, which is a number.

WIZ_REPO=""
WIZ_FORCE=0
WIZ_QUIT=0
WIZ_EOF=0
WIZ_CFG="{}"
WIZ_SCAFFOLD=""
WIZ_JSON=0
WIZ_WROTE=()
WIZ_KEPT=()
WIZ_SKIPPED=()
WIZ_FAILED=()
# What `handoff doctor` said, kept apart from everything else the wizard did:
# a required check is the one fact that decides whether this setup is finished.
WIZ_DOCTOR_CHECKED=0
WIZ_DOCTOR_FAILED=""
WIZ_DOCTOR_WARNINGS=""

# With --json the interview goes to stderr and stdout carries one object: the
# same division doctor and status already make.
wiz_printf() {
  if [[ "$WIZ_JSON" -eq 1 ]]; then
    printf "$@" >&2
  else
    printf "$@"
  fi
}
wiz_say() { wiz_printf '%s\n' "$*"; }
wiz_step() { wiz_printf '\n%s\n' "$*"; }
wiz_stopped() { [[ "$WIZ_QUIT" -eq 1 || "$WIZ_EOF" -eq 1 ]]; }

# A terminal sends arrow keys as escape sequences, and a plain `read` would take
# them as the answer ("^[[A" is not a model id). They are stripped - twice,
# because one keystroke can arrive as several - and the question says why rather
# than complaining about the characters it just received.
wiz_strip_escapes() { # [variable name]
  local var="${1:-REPLY}" value
  value="${!var}"
  [[ "$value" == *$'\033'* ]] || return 0
  value="$(printf '%s' "$value" | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g; s/\x1b//g')"
  printf -v "$var" '%s' "$value"
  wiz_say ""
  wiz_say "  (arrow keys are not an answer here: type it, or press enter)"
}
wiz_wrote() { WIZ_WROTE+=("$1"); }
wiz_kept() { WIZ_KEPT+=("$1"); }
wiz_skip() { WIZ_SKIPPED+=("$1"); }
wiz_fail() { WIZ_FAILED+=("$1"); }

# The config with the machine file underneath it: what a run in this repo would
# actually read.
wiz_reload() {
  # In a repo: the repo file with the machine file underneath it. With no repo
  # there is nothing to merge, and effective_config would hand back an empty
  # object — so the machine file is read on its own.
  if [[ -n "$WIZ_REPO" ]]; then
    WIZ_CFG="$(effective_config "$WIZ_REPO/.handoff.json")"
  else
    WIZ_CFG="$(cat "$USER_CONFIG" 2>/dev/null || printf '{}')"
  fi
  jq -e . >/dev/null 2>&1 <<<"$WIZ_CFG" || WIZ_CFG="{}"
}

wiz_user_get() { # <filter over the machine file>
  [[ -f "$USER_CONFIG" ]] || return 0
  jq -r "$1 // empty" "$USER_CONFIG" 2>/dev/null || true
}

# Every answer goes through the one writer. In a repo that is the repo file (the
# facts a run there uses); with no repo, the machine file, which is where a
# provider's plan belongs anyway.
wiz_cfg() {
  local scope="" out
  [[ -n "$WIZ_REPO" ]] || scope="--user"
  # </dev/null: the child must never eat the answer to the next question.
  if out="$("$BIN_DIR/handoff" config ${scope:+"$scope"} "$@" 2>&1 </dev/null)"; then
    wiz_wrote "config ${scope:+$scope }$*"
    wiz_reload
    return 0
  fi
  wiz_printf '\n  ! %s\n' "${out##*$'\n'}"
  wiz_fail "config ${scope:+$scope }$*"
  return 1
}

wiz_user_cfg() { # the machine file, always (an allowance describes the account)
  local out
  if out="$("$BIN_DIR/handoff" config --user "$@" 2>&1 </dev/null)"; then
    wiz_wrote "config --user $*"
    return 0
  fi
  wiz_printf '\n  ! %s\n' "${out##*$'\n'}"
  wiz_fail "config --user $*"
  return 1
}

# One line of input. Empty keeps the default; `q` stops the wizard; end of input
# (a pipe that ran out) stops it the same way, without a half-asked question
# being read as an answer.
wiz_ask() { # <label> <default> -> REPLY
  local label="$1" default="${2:-}" shown=""
  [[ -n "$default" ]] && shown=" [$default]"
  wiz_printf '  %s%s: ' "$label" "$shown"
  if ! IFS= read -r REPLY; then
    REPLY=""
    WIZ_EOF=1
    wiz_printf '\n'
    return 1
  fi
  wiz_strip_escapes
  case "$REPLY" in
  q | Q | quit | exit)
    WIZ_QUIT=1
    return 1
    ;;
  esac
  [[ -z "$REPLY" ]] && REPLY="$default"
  return 0
}

wiz_yesno() { # <question> <y|n default> -> 0 yes
  local question="$1" default="${2:-y}" hint answer
  [[ "$default" == "y" ]] && hint="Y/n" || hint="y/N"
  wiz_printf '  %s [%s]: ' "$question" "$hint"
  if ! IFS= read -r answer; then
    WIZ_EOF=1
    wiz_printf '\n'
    return 1
  fi
  wiz_strip_escapes answer
  case "$answer" in
  q | Q | quit | exit)
    WIZ_QUIT=1
    return 1
    ;;
  esac
  answer="${answer:-$default}"
  case "${answer:0:1}" in
  y | Y) return 0 ;;
  n | N) return 1 ;;
  *)
    [[ "$default" == "y" ]]
    ;;
  esac
}

wiz_version() { # a short version line, or nothing
  local cmd="$1" out=""
  case "$cmd" in
  python3) out="$(python3 --version 2>/dev/null || true)" ;;
  *) out="$("$cmd" --version 2>/dev/null | head -1 || true)" ;;
  esac
  printf '%s' "$(cut -c1-52 <<<"$out")"
}

# --- steps -------------------------------------------------------------------

wiz_welcome() {
  wiz_say "handoff setup"
  wiz_say ""
  wiz_say "  handoff hands one scoped brief to a cheaper worker CLI and gives the"
  wiz_say "  branch back to you to review. This asks a few questions and writes two"
  wiz_say "  files: this repo's .handoff.json and your machine's"
  wiz_say "  ~/.config/handoff/config.json."
  wiz_say ""
  wiz_say "  It never asks for a credential: each worker keeps its own login. An"
  wiz_say "  empty answer keeps the value that is already there, and q at any"
  wiz_say "  question stops here with what is written already written."
}

wiz_diagnostics() {
  wiz_step "1/7  what this machine has"
  local missing=0 name detail
  for name in git jq timeout; do
    if command -v "$name" >/dev/null 2>&1; then
      detail="$(wiz_version "$name")"
      wiz_say "  = $name   ${detail:-(on PATH)}"
    else
      wiz_say "  ! $name   not on PATH (required)"
      missing=1
    fi
  done
  for name in sha256sum curl python3; do
    if command -v "$name" >/dev/null 2>&1; then
      detail="$(wiz_version "$name")"
      wiz_say "  = $name   ${detail:-(on PATH)}"
    else
      case "$name" in
      sha256sum) wiz_say "  - sha256sum   missing; a worker that edits share/ would go unnoticed" ;;
      curl) wiz_say "  - curl   missing; the live quota probes need it (--local does not)" ;;
      python3) wiz_say "  - python3   missing; the management interface needs it, a run does not" ;;
      esac
    fi
  done
  if [[ -n "$WIZ_REPO" ]]; then
    wiz_say "  = repository   $WIZ_REPO"
    if git -C "$WIZ_REPO" rev-parse --verify -q HEAD >/dev/null 2>&1; then
      wiz_say "  = first commit   $(git -C "$WIZ_REPO" rev-parse --short HEAD)"
    else
      wiz_say "  ! first commit   none yet; a run snapshots the tree and needs one"
      wiz_fail "first commit: no commits yet in $WIZ_REPO"
    fi
  else
    wiz_say "  - repository   not in a git repository; the per-repo half is skipped"
  fi
  if [[ "$missing" -eq 1 ]]; then
    wiz_say ""
    wiz_say "  git, jq and timeout are what a run is made of. Install them, then run"
    wiz_say "  handoff init again; nothing has been asked yet."
    return 2
  fi
  return 0
}

wiz_claude() {
  wiz_step "2/7  claude code"
  if command -v claude >/dev/null 2>&1; then
    local v
    v="$(claude --version 2>/dev/null | head -1 | cut -c1-48 || true)"
    wiz_say "  = claude   ${v:-(on PATH)}"
    wiz_say "    claude writes the brief and reviews the diff; handoff only hands the"
    wiz_say "    edit to a worker and gives the branch back."
    wiz_say "    claude can also do the edit as a worker (asked in step 3); that spends your"
    wiz_say "    claude usage, so give it a cheap model such as haiku."
    wiz_say "    plugin:     /plugin install handoff@handoff-harness   (inside claude code)"
    wiz_say "    no prompts: add Bash(handoff:*) to .claude/settings.json"
  else
    wiz_say "  - claude   not on PATH; the harness still runs, but nothing reviews"
    wiz_say "    the diff, and a benchmark has no baseline to measure savings against."
    wiz_skip "claude: not on PATH"
  fi
  return 0
}

# The optional helper agy needs: the one provider whose allowance is unreachable
# without a second CLI. Installs only on a yes, and never a login: that is the
# account's own business.
wiz_agy_helper() {
  local tool="" cand
  if [[ -n "${HANDOFF_ANTIGRAVITY_USAGE:-}" ]]; then
    command -v "$HANDOFF_ANTIGRAVITY_USAGE" >/dev/null 2>&1 &&
      tool="$HANDOFF_ANTIGRAVITY_USAGE"
  else
    for cand in antigravity-usage antigravity_usage; do
      if command -v "$cand" >/dev/null 2>&1; then
        tool="$cand"
        break
      fi
    done
  fi

  wiz_say ""
  wiz_say "  agy keeps its allowance in its own /usage and writes no number down."
  wiz_say "  antigravity-usage (npm, MIT) reads the same account; without it agy's"
  wiz_say "  quota row says why it has no figure."
  if [[ -n "$tool" ]]; then
    wiz_say "  = $tool is installed"
    wiz_agy_probe "$tool"
    return 0
  fi
  if ! command -v npm >/dev/null 2>&1; then
    wiz_say "  - npm is not on PATH, so it cannot be installed from here."
    wiz_say "    the command is: npm install -g antigravity-usage"
    wiz_skip "antigravity-usage: npm is not on PATH"
    return 0
  fi
  if ! wiz_yesno "install antigravity-usage now (npm install -g)?" n; then
    wiz_say "  kept out. later: npm install -g antigravity-usage"
    wiz_skip "antigravity-usage: not installed by choice"
    return 0
  fi
  local log
  log="$(mktemp 2>/dev/null || true)"
  wiz_say "  running: npm install -g antigravity-usage"
  if npm install -g antigravity-usage >"${log:-/dev/null}" 2>&1; then
    wiz_say "  = installed"
    wiz_wrote "npm install -g antigravity-usage"
    tool="antigravity-usage"
    command -v antigravity-usage >/dev/null 2>&1 || tool="antigravity_usage"
    wiz_say ""
    wiz_say "  its own login is yours: antigravity-usage login   (opens a browser)"
    if wiz_ask "press enter once you are logged in, or type skip" ""; then
      case "${REPLY:-done}" in
      skip | s) wiz_skip "antigravity-usage: installed, not logged in yet" ;;
      *) wiz_agy_probe "$tool" ;;
      esac
    fi
  else
    wiz_say "  ! npm failed; the last lines:"
    tail -3 "${log:-/dev/null}" 2>/dev/null | sed 's/^/      /' || true
    wiz_fail "npm install -g antigravity-usage"
  fi
  [[ -n "${log:-}" ]] && rm -f "$log"
  return 0
}

wiz_agy_probe() { # <tool>: its own stderr is the better sentence
  local tool="$1" err body first
  err="$(mktemp 2>/dev/null || true)"
  if body="$("$tool" quota --json 2>"${err:-/dev/null}")" && [[ -n "$body" ]]; then
    wiz_say "  = $tool answered: agy's allowance will show as a window"
    wiz_kept "$tool reads agy's allowance"
  else
    first="$(grep -m1 -v '^[[:space:]]*$' "${err:-/dev/null}" 2>/dev/null |
      sed 's/^[^A-Za-z]*//' | cut -c1-96 || true)"
    wiz_say "  ! $tool did not answer: ${first:-quota --json printed nothing}"
    wiz_say "    run: $tool login     then: handoff quota --live"
    wiz_fail "$tool: ${first:-no answer}"
  fi
  [[ -n "${err:-}" ]] && rm -f "$err"
  return 0
}

# The starter config lands before the first question about workers: every
# repo-level write after that needs a file to write into, and a person who
# interrupts the wizard should still find a config a run accepts.
wiz_repo_files() {
  WIZ_SCAFFOLD=""
  [[ -n "$WIZ_REPO" ]] || return 0
  WIZ_SCAFFOLD="$(init_scaffold "$WIZ_FORCE" 0 2>&1)" || true
  if grep -q 'wrote   .handoff.json' <<<"$WIZ_SCAFFOLD"; then
    wiz_wrote ".handoff.json (starter)"
  else
    wiz_kept ".handoff.json (already there)"
  fi
  if grep -q 'wrote   .gitignore ignores .handoff/' <<<"$WIZ_SCAFFOLD"; then
    wiz_wrote ".gitignore ignores .handoff/"
  else
    wiz_kept ".gitignore ignores .handoff/"
  fi
  wiz_reload
  return 0
}

# What a run would actually use: a worker the config knows, that is not
# disabled, whose CLI is on PATH. The wizard asks about this set and nothing
# else, so it cannot offer a worker that would fail at run time.
wiz_usable() {
  local -a names=()
  local name cmd
  mapfile -t names < <(jq -r '(.workers // {}) | keys[]' <<<"$WIZ_CFG" 2>/dev/null || true)
  for name in ${names[@]+"${names[@]}"}; do
    [[ "$(jq -r --arg w "$name" 'if .workers[$w].enabled == false then "false" else "true" end' <<<"$WIZ_CFG" 2>/dev/null || true)" == "false" ]] && continue
    cmd="$(jq -r --arg w "$name" '.workers[$w].command // empty' <<<"$WIZ_CFG" 2>/dev/null || true)"
    command -v "${cmd:-$name}" >/dev/null 2>&1 || continue
    printf '%s\n' "$name"
  done
}

# --- the models question -----------------------------------------------------
# A CLI that publishes its catalogue is asked for it (`handoff models`), so the
# answer is picked from ids that exist. The rest have no listing command, and
# inventing one is not an option: their adapter prints how a person chooses,
# which is what they actually need. Both replace a free-text question nobody
# could answer from memory.
#
# Two globals carry the answer between the helpers: IDS (the chosen ids) and
# DEFAULT_ID (the one a run uses when --model is not passed).

# The adapter's own instructions, indented, as the wizard prints them.
wiz_instructions() { # <json doc>
  local line
  while IFS= read -r line; do
    [[ -n "$line" ]] && wiz_say "      $line"
  done < <(jq -r '.workers[0].instructions // empty' <<<"$1" 2>/dev/null || true)
}

# Numbered pick. Fills IDS and returns 0; returns 2 when the answer was empty
# (keep what is configured) and 1 when it was stopped or never valid.
wiz_select() { # <json doc> <name> <current>
  local doc="$1" name="$2" current="$3" count answer i tries=0 ok idx m hint
  local -a models=() picked=()
  mapfile -t models < <(jq -r '.workers[0].models[] | .id' <<<"$doc" 2>/dev/null || true)
  count=${#models[@]}
  [[ "$count" -gt 0 ]] || return 1

  wiz_say "    $name offers $count model(s):"
  idx=1
  for m in "${models[@]}"; do
    wiz_say "      $idx. $m"
    idx=$((idx + 1))
  done
  wiz_say ""

  hint="numbers or all"
  [[ -n "$current" ]] && hint="numbers or all; empty keeps $current"
  while true; do
    if ! wiz_ask "models to use for $name ($hint)" ""; then
      return 1
    fi
    if [[ -z "$REPLY" ]]; then
      return 2
    fi
    IDS=()
    if [[ "$REPLY" == "all" || "$REPLY" == "a" ]]; then
      IDS=("${models[@]}")
      return 0
    fi
    answer="${REPLY//,/ }"
    picked=()
    ok=1
    for i in $answer; do
      if [[ "$i" =~ ^[0-9]+$ ]] && ((i >= 1 && i <= count)); then
        picked+=("${models[i - 1]}")
      else
        ok=0
      fi
    done
    if [[ "$ok" -eq 1 && ${#picked[@]} -gt 0 ]]; then
      IDS=("${picked[@]}")
      return 0
    fi
    # A number that is not on the list is asked again, not quietly read as
    # something else: the whole point of a list is that it can be trusted.
    tries=$((tries + 1))
    if [[ "$tries" -ge 3 ]]; then
      if [[ -n "$current" ]]; then
        wiz_say "  ! not a number on that list; kept $current"
      else
        wiz_say "  ! not a number on that list; kept the CLI's own default"
      fi
      wiz_skip "workers.$name.models: no valid selection"
      return 1
    fi
    wiz_say "  ! enter numbers from 1 to $count, separated by commas (or all)"
  done
}

# Which of the chosen ids a run uses. Only asked when there is a choice.
wiz_default_model() { # <name> <ids...>
  local name="$1" answer tries=0 idx m
  shift
  local -a ids=("$@")
  DEFAULT_ID="${ids[0]}"
  [[ ${#ids[@]} -gt 1 ]] || return 0

  wiz_say "    which one should a run use by default?"
  idx=1
  for m in "${ids[@]}"; do
    wiz_say "      $idx. $m"
    idx=$((idx + 1))
  done
  while true; do
    if ! wiz_ask "default model for $name (number, empty = 1 = ${ids[0]})" "1"; then
      return 1
    fi
    answer="$REPLY"
    if [[ "$answer" =~ ^[0-9]+$ ]] && ((answer >= 1 && answer <= ${#ids[@]})); then
      DEFAULT_ID="${ids[answer - 1]}"
      return 0
    fi
    tries=$((tries + 1))
    if [[ "$tries" -ge 3 ]]; then
      wiz_say "  ! not a number on that list; using ${ids[0]}"
      return 0
    fi
    wiz_say "  ! enter a number from 1 to ${#ids[@]}"
  done
}

# One worker's models, asked the way this CLI allows.
wiz_models_for() { # <name>
  local name="$1" doc src cur csv
  doc="$("$BIN_DIR/handoff" models --worker "$name" --json 2>/dev/null </dev/null || true)"
  if ! jq -e . >/dev/null 2>&1 <<<"${doc:-null}"; then
    wiz_skip "workers.$name.models: handoff models printed nothing usable"
    return 0
  fi
  src="$(jq -r '.workers[0].source // "unknown"' <<<"$doc")"
  cur="$(jq -r '.workers[0].model // empty' <<<"$doc")"

  if [[ "$src" == "listed" ]]; then
    IDS=()
    wiz_select "$doc" "$name" "$cur"
    case "$?" in
    0) ;;
    2)
      wiz_kept "workers.$name.default${cur:+ = $cur}"
      return 0
      ;;
    *)
      wiz_stopped && return 1
      return 0
      ;;
    esac
    csv="$(printf '%s,' "${IDS[@]}")"
    csv="${csv%,}"
    wiz_cfg set "workers.$name.models" "$csv" || return 0
    if wiz_default_model "$name" "${IDS[@]}"; then
      wiz_cfg set "workers.$name.default" "$DEFAULT_ID" || true
    fi
    wiz_stopped && return 1
    return 0
  fi

  # No list: either the CLI has no listing command (say how to choose) or it was
  # asked and could not answer (say why, and how to retry). Printing "its adapter
  # says how:" and then nothing would be worse than either.
  if [[ "$src" == "unavailable" ]]; then
    wiz_say "  ! $name was not asked: $(jq -r '.workers[0].reason // "no reason given"' <<<"$doc")"
    wiz_say "    handoff models --worker $name --refresh   tries again"
    if [[ -n "$(jq -r '.workers[0].instructions // empty' <<<"$doc")" ]]; then
      wiz_say "    until then, its adapter says how to choose:"
      wiz_instructions "$doc"
    fi
  else
    wiz_say "    handoff cannot ask $name for its models. Its adapter says how:"
    wiz_instructions "$doc"
  fi
  wiz_say ""
  if ! wiz_ask "model ids for $name, comma separated (empty = the CLI's own default)" ""; then
    return 1
  fi
  if [[ -z "$REPLY" ]]; then
    wiz_kept "workers.$name.default${cur:+ = $cur}"
    return 0
  fi
  csv="$REPLY"
  # A bad id is refused by `handoff config` itself, which prints why and records
  # the failure; the wizard does not keep a second copy of that rule.
  if ! wiz_cfg set "workers.$name.models" "$csv"; then
    return 0
  fi
  wiz_say "    the first id becomes the default; a run can still pass --model"
  wiz_cfg set "workers.$name.default" "${csv%%,*}" || true
  return 0
}

wiz_workers() {
  wiz_step "3/7  workers"
  wiz_say "  a worker is a CLI that does the edit. One adapter ships per provider;"
  wiz_say "  only the ones on PATH are offered here."
  wiz_say ""
  local f name cmd disabled asked
  local -a offered=()
  for f in "$SHARE_DIR"/workers/*.sh; do
    [[ -f "$f" ]] || continue
    name="$(basename "$f" .sh)"
    cmd="$(jq -r --arg w "$name" '.workers[$w].command // empty' <<<"$WIZ_CFG" 2>/dev/null || true)"
    [[ -n "$cmd" ]] || cmd="$name"
    if ! command -v "$cmd" >/dev/null 2>&1; then
      wiz_say "  - $name   not on PATH (needs '$cmd'); skipped"
      wiz_skip "workers.$name: '$cmd' is not on PATH"
      continue
    fi
    disabled=0
    [[ "$(jq -r --arg w "$name" 'if .workers[$w].enabled == false then "false" else "true" end' <<<"$WIZ_CFG" 2>/dev/null || true)" == "false" ]] && disabled=1

    # The question is asked of every CLI that is here, current state as the
    # default: pressing enter walks through a machine that is already set up
    # without changing a thing, and "no" is written down (enabled: false) instead
    # of being forgotten, so a run honours it.
    asked="$name"
    [[ "$cmd" != "$name" ]] && asked="$name (command: $cmd)"
    if [[ "$disabled" -eq 1 ]]; then
      if wiz_yesno "use $asked? (turned off in the config)" n; then
        wiz_cfg enable "$name" || true
        disabled=0
      else
        wiz_kept "workers.$name stays off"
        continue
      fi
    else
      if ! wiz_yesno "use $asked?" y; then
        wiz_stopped && return 1
        wiz_cfg disable "$name" || true
        wiz_skip "workers.$name: turned off"
        continue
      fi
    fi

    if [[ "$(jq -r --arg w "$name" '.workers | has($w)' <<<"$WIZ_CFG" 2>/dev/null || true)" == "true" ]]; then
      wiz_kept "workers.$name"
    else
      wiz_cfg add-worker "$name" || true
    fi
    offered+=("$name")
    wiz_models_for "$name" || true
    [[ "$name" == "agy" ]] && wiz_agy_helper
    wiz_stopped && return 1
  done
  if [[ ${#offered[@]} -eq 0 ]]; then
    wiz_say ""
    wiz_say "  no worker CLI is on PATH yet. Install one (agy, vibe, copilot or"
    wiz_say "  opencode), then run handoff init again: nothing else needs it now."
  fi
  wiz_reload
  return 0
}

wiz_defaults() {
  wiz_step "4/7  how a run behaves"
  local -a usable=()
  local current reply
  mapfile -t usable < <(wiz_usable)

  if [[ ${#usable[@]} -gt 0 ]]; then
    wiz_say "  usable: ${usable[*]}"
    current="$(jq -r '.default_worker // empty' <<<"$WIZ_CFG" 2>/dev/null || true)"
    if wiz_ask "default worker" "${current:-${usable[0]}}"; then
      reply="$REPLY"
      local found=0 w
      for w in "${usable[@]}"; do [[ "$w" == "$reply" ]] && found=1; done
      if [[ "$found" -eq 1 ]]; then
        if [[ "$reply" == "$current" ]]; then
          wiz_kept "default_worker = $reply"
        else
          wiz_cfg set default_worker "$reply" || true
        fi
      else
        wiz_say "  ! '$reply' is not one of ${usable[*]}; kept ${current:-${usable[0]}}"
        wiz_skip "default_worker: '$reply' is not usable"
      fi
    fi
  else
    wiz_say "  no usable worker is configured, so there is no default to pick."
    wiz_skip "default_worker: no usable worker"
  fi

  # The same bounds doctor checks, applied before the write: the wizard must not
  # be able to leave behind a config that `handoff doctor` rejects.
  current="$(jq -r '.timeouts.worker // empty' <<<"$WIZ_CFG" 2>/dev/null || true)"
  if wiz_ask "worker timeout in seconds (30-86400)" "${current:-420}"; then
    if [[ ! "$REPLY" =~ ^[0-9]+$ ]] || ((REPLY < 30 || REPLY > 86400)); then
      wiz_say "  ! that is not a timeout; kept ${current:-420}s"
      wiz_skip "timeouts.worker: '$REPLY' is out of range"
    elif [[ "$REPLY" != "$current" ]]; then
      wiz_cfg set timeouts.worker "$REPLY" || true
    fi
  fi
  current="$(jq -r '.continue.rounds // 0' <<<"$WIZ_CFG" 2>/dev/null || true)"
  if wiz_ask "resume rounds when a worker stops short (0-9)" "${current:-0}"; then
    if [[ ! "$REPLY" =~ ^[0-9]+$ ]] || ((REPLY > 9)); then
      wiz_say "  ! resume rounds are 0 to 9; kept ${current:-0}"
      wiz_skip "continue.rounds: '$REPLY' is out of range"
    elif [[ "$REPLY" != "$current" ]]; then
      wiz_cfg set continue.rounds "$REPLY" || true
    fi
  fi
  wiz_reload
  return 0
}

# The one number handoff cannot discover. A typed figure is stamped with the day
# it was typed and the interface shows its age, so it never pretends to be live.
wiz_allowances() {
  wiz_step "5/7  allowances"
  wiz_say "  a monthly allowance is the one figure no CLI here publishes for you."
  wiz_say "  Type it once (USD, for the plan), or leave it empty: unknown is the"
  wiz_say "  honest answer for a plan you have not priced, and a typed figure is"
  wiz_say "  stamped with today's date."
  wiz_say ""
  # The display currency for prices and estimates. A *price* is still typed by you
  # and never fetched - nothing here can verify a vendor's catalogue. A *rate* is
  # the opposite: it is published, so it is read from the ECB's daily table and
  # offered as the default. A number you type wins over it, and whichever is used
  # is stamped with its date and its source.
  local cur_code cur_rate want fetched fdate fsrc line default_rate
  cur_code="$(wiz_user_get '.currency.code')"
  cur_rate="$(wiz_user_get '.currency.per_usd')"
  if wiz_ask "display currency for prices and estimates (3-letter code, empty = USD)" \
    "${cur_code:-USD}"; then
    want="${REPLY^^}"
    if [[ ! "$want" =~ ^[A-Z]{3}$ ]]; then
      wiz_say "  ! a currency code is three letters; kept ${cur_code:-USD}"
      wiz_skip "currency.code: '$REPLY' is not a code"
      want="${cur_code:-USD}"
    elif [[ "$want" == "${cur_code:-USD}" ]]; then
      wiz_kept "currency = ${cur_code:-USD}${cur_rate:+ at $cur_rate per USD}"
    else
      wiz_user_cfg set currency.code "$want" || true
    fi
  else
    want="${cur_code:-USD}"
  fi

  if [[ "$want" != "USD" ]]; then
    fetched=""
    fdate=""
    fsrc=""
    default_rate="$cur_rate"
    if line="$(currency_per_usd "$want" 0 2>/dev/null)" && [[ -n "$line" ]]; then
      fetched="${line%% *}"
      line="${line#* }"
      fdate="${line%% *}"
      fsrc="${line##* }"
      default_rate="$fetched"
      wiz_say "  = 1 USD = $fetched $want   ($fsrc reference rate, $fdate)"
      wiz_say "    press enter to use it, or type your own rate"
    else
      wiz_say "  - no rate could be fetched just now (offline, or curl is missing);"
      wiz_say "    type one, or leave it empty and amounts stay in USD"
    fi
    if wiz_ask "how many $want per USD (empty = leave it out, so amounts stay in USD)" \
      "$default_rate"; then
      if [[ -z "$REPLY" ]]; then
        wiz_say "  no rate set: prices and estimates stay in USD until you set one"
        wiz_skip "currency.per_usd: no rate set"
      elif [[ "$REPLY" =~ ^0*([.]0*)?$ ]]; then
        wiz_say "  ! a rate is above zero; left unset, so amounts stay in USD"
        wiz_fail "currency.per_usd: '$REPLY' is not above zero"
      elif [[ "$REPLY" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
        if [[ "$REPLY" == "$cur_rate" && -z "$fetched" ]]; then
          wiz_kept "currency.per_usd = $REPLY"
        else
          wiz_user_cfg set currency.per_usd "$REPLY" || true
          # Whether this number came from the reference table or from you is part
          # of the fact: `handoff prices` says which one it is showing.
          if [[ -n "$fetched" && "$REPLY" == "$fetched" ]]; then
            wiz_user_cfg set currency.source "${fsrc:-ecb}" || true
          else
            wiz_user_cfg set currency.source typed || true
          fi
        fi
      else
        wiz_say "  ! a rate is a number; left unset, so amounts stay in USD"
        wiz_fail "currency.per_usd: '$REPLY' is not a number"
      fi
    fi
  fi

  local name monthly reset at
  local -a names=()
  mapfile -t names < <(wiz_usable)
  if [[ ${#names[@]} -eq 0 ]]; then
    wiz_say "  no worker is configured, so there is nothing to price."
    wiz_skip "credits.*: no worker configured"
    return 0
  fi
  for name in "${names[@]}"; do
    monthly="$(wiz_user_get --arg k "$name" '.credits[$k].monthly_usd')"
    if [[ -n "$monthly" && "$WIZ_FORCE" -eq 0 ]]; then
      reset="$(wiz_user_get --arg k "$name" '.credits[$k].reset_day')"
      at="$(wiz_user_get --arg k "$name" '.credits[$k].used_at')"
      wiz_say "  = credits.$name: \$$monthly/month, reset day ${reset:-1}" \
        "${at:+ (usage typed $at)}; kept (--force asks again)"
      wiz_kept "credits.$name.monthly_usd"
      continue
    fi
    if ! wiz_ask "monthly allowance in USD for $name (empty = unknown)" ""; then
      wiz_stopped && return 1
    fi
    if [[ -z "$REPLY" ]]; then
      wiz_skip "credits.$name.monthly_usd: left unknown"
      continue
    fi
    if [[ ! "$REPLY" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
      wiz_say "  ! that is not a number; kept it unknown"
      wiz_fail "credits.$name.monthly_usd: '$REPLY' is not a number"
      continue
    fi
    wiz_user_cfg set "credits.$name.monthly_usd" "$REPLY" || continue
    if wiz_ask "spent so far this cycle in USD (empty = count this machine's runs)" ""; then
      if [[ -n "$REPLY" ]]; then
        if [[ "$REPLY" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
          wiz_user_cfg set "credits.$name.used_usd" "$REPLY" || true
        else
          wiz_say "  ! that is not a number; the window counts this machine's runs"
          wiz_fail "credits.$name.used_usd: '$REPLY' is not a number"
        fi
      fi
    fi
    if wiz_ask "reset day of the month, 1-28" "1"; then
      if [[ "$REPLY" =~ ^[0-9]+$ ]] && ((REPLY >= 1 && REPLY <= 28)); then
        wiz_user_cfg set "credits.$name.reset_day" "$REPLY" || true
      else
        wiz_say "  ! reset_day must be 1 to 28; kept 1"
      fi
    fi
  done
  return 0
}

wiz_safety() {
  wiz_step "6/7  what a run may never touch"
  if [[ -z "$WIZ_REPO" ]]; then
    wiz_say "  not in a git repository: there is nothing to protect here."
    wiz_say "  Run handoff init inside a repo and it asks about the paths a worker"
    wiz_say "  may not write; the answer only means anything per repository."
    wiz_skip "forbidden/refuse_if_exists: no repository"
    return 0
  fi

  # The starter file was written before the first question (a repo-level write
  # needs a config to write into) and reported there; this only asks the paths.
  wiz_reload

  local forbidden refuse prefix
  forbidden="$(jq -r '(.forbidden // []) | join(", ")' <<<"$WIZ_CFG" 2>/dev/null || true)"
  if wiz_ask "paths a worker must never write, comma separated" \
    "${forbidden:-.handoff.json}"; then
    # Written only when it changed: a re-run that keeps every answer keeps the
    # file exactly as it was.
    if [[ -n "$REPLY" && "$REPLY" != "$forbidden" ]]; then
      wiz_cfg set forbidden "$REPLY" || true
    elif [[ -n "$forbidden" ]]; then
      wiz_kept "forbidden = $forbidden"
    fi
  fi
  refuse="$(jq -r '(.refuse_if_exists // []) | join(", ")' <<<"$WIZ_CFG" 2>/dev/null || true)"
  if wiz_ask "paths that must not exist before a run, comma separated (a .env)" \
    "${refuse:-.env}"; then
    if [[ "$REPLY" != "$refuse" ]]; then
      wiz_cfg set refuse_if_exists "$REPLY" || true
    elif [[ -n "$refuse" ]]; then
      wiz_kept "refuse_if_exists = $refuse"
    fi
  fi
  prefix="$(jq -r '.branch_prefix // empty' <<<"$WIZ_CFG" 2>/dev/null || true)"
  if wiz_ask "branch prefix" "${prefix:-handoff/}"; then
    if [[ -n "$REPLY" && "$REPLY" != "$prefix" ]]; then
      wiz_cfg set branch_prefix "$REPLY" || true
    elif [[ -n "$prefix" ]]; then
      wiz_kept "branch_prefix = $prefix"
    fi
  fi
  wiz_reload
  return 0
}

wiz_verify() {
  wiz_step "7/7  checking it"
  WIZ_DOCTOR_CHECKED=0
  WIZ_DOCTOR_FAILED=""
  WIZ_DOCTOR_WARNINGS=""
  if [[ -z "$WIZ_REPO" ]]; then
    wiz_say "  not in a git repository, so the per-repo checks are skipped here:"
    wiz_say "  run handoff doctor inside a repo after handoff init has set it up."
    wiz_skip "doctor: no repository to check"
    return 0
  fi
  local doc="" rc=0
  doc="$("$BIN_DIR/handoff" doctor --json 2>/dev/null </dev/null)" || rc=$?
  if ! jq -e . >/dev/null 2>&1 <<<"$doc"; then
    wiz_say "  ! handoff doctor printed nothing usable"
    wiz_fail "doctor: no JSON"
    return 1
  fi
  WIZ_DOCTOR_CHECKED=1
  WIZ_DOCTOR_FAILED="$(jq -r '.failed // 0' <<<"$doc" 2>/dev/null || printf '0')"
  WIZ_DOCTOR_WARNINGS="$(jq -r '.warnings // 0' <<<"$doc" 2>/dev/null || printf '0')"
  local summary
  summary="$(jq -r '
    "  \(.passed) passed, \(.failed) failed, \(.warnings) warning(s)",
    (.checks[] | select(.status != "ok")
     | "  \(if .status == "fail" then "!" else "-" end) \(.name): \(.detail)")' <<<"$doc")"
  wiz_say "$summary"
  # doctor owns the answer to "can a run start here". A required check that
  # fails is not a note to print beside a success message: it means this setup
  # is unfinished, and the mark below must not be written.
  if [[ "$WIZ_DOCTOR_FAILED" != "0" ]]; then
    wiz_say ""
    wiz_say "  a required check fails, so this setup is not finished."
    wiz_say "  nothing was marked as set up: fix what is above, then run"
    wiz_say "  handoff init again and it asks only what is still open."
    wiz_fail "doctor: $WIZ_DOCTOR_FAILED required check(s) failed"
    return 1
  fi
  return 0
}

wiz_summary() { # <json> <state: done|stopped>
  local json="$1" state="$2" line
  local cfgpath="$USER_CONFIG"
  [[ -n "$WIZ_REPO" ]] && cfgpath="$WIZ_REPO/.handoff.json"
  if [[ "$json" -eq 1 ]]; then
    # doctor's own counts travel with the answer, so a script can tell "set up"
    # from "set up with notes" without parsing prose.
    local doctor
    doctor="$(jq -nc --argjson checked "${WIZ_DOCTOR_CHECKED:-0}" \
      --arg failed "${WIZ_DOCTOR_FAILED:-}" --arg warnings "${WIZ_DOCTOR_WARNINGS:-}" '
      {checked: ($checked == 1),
       failed: (if $failed == "" then null else ($failed | tonumber) end),
       warnings: (if $warnings == "" then null else ($warnings | tonumber) end)}')"
    jq -n --arg repo "${WIZ_REPO:-}" --arg config "$cfgpath" --arg state "$state" \
      --argjson doctor "$doctor" \
      --arg at "$(wiz_user_get '.setup.completed_at')" \
      --argjson wrote "$(json_lines ${WIZ_WROTE[@]+"${WIZ_WROTE[@]}"})" \
      --argjson kept "$(json_lines ${WIZ_KEPT[@]+"${WIZ_KEPT[@]}"})" \
      --argjson skipped "$(json_lines ${WIZ_SKIPPED[@]+"${WIZ_SKIPPED[@]}"})" \
      --argjson failed "$(json_lines ${WIZ_FAILED[@]+"${WIZ_FAILED[@]}"})" \
      '{repo: (if $repo == "" then null else $repo end), config: $config,
        setup: {state: $state, completed_at: (if $at == "" then null else $at end)},
        doctor: $doctor,
        wrote: $wrote, kept: $kept, skipped: $skipped, failed: $failed}'
    return 0
  fi
  printf '\n'
  if [[ ${#WIZ_WROTE[@]} -gt 0 ]]; then
    for line in "${WIZ_WROTE[@]}"; do printf '  wrote    %s\n' "$line"; done
  fi
  if [[ ${#WIZ_KEPT[@]} -gt 0 ]]; then
    for line in "${WIZ_KEPT[@]}"; do printf '  kept     %s\n' "$line"; done
  fi
  if [[ ${#WIZ_SKIPPED[@]} -gt 0 ]]; then
    for line in "${WIZ_SKIPPED[@]}"; do printf '  skipped  %s\n' "$line"; done
  fi
  if [[ ${#WIZ_FAILED[@]} -gt 0 ]]; then
    for line in "${WIZ_FAILED[@]}"; do printf '  failed   %s\n' "$line"; done
  fi
  if [[ "$state" == "incomplete" ]]; then
    printf '\nsetup: incomplete\n'
    printf 'not set up: a required check still fails (above). Nothing marked this\n'
    printf 'machine as set up, so handoff init will ask the rest again; everything\n'
    printf 'written above stays written.\n'
    return 0
  fi
  if [[ "$state" == "done-with-warnings" ]]; then
    printf '\nsetup: done with warnings\n'
    printf 'set up, with the notes above.\n'
    printf '  handoff doctor    re-check at any time\n'
    printf '  handoff           the interface (tab 2 manages workers)\n'
    return 0
  fi
  if [[ "$state" == "stopped" ]]; then
    printf '\nstopped: what is written stays written. handoff init picks it up from\n'
    printf 'here and asks the rest.\n'
  elif [[ "$state" == "blocked" ]]; then
    printf '\nnothing more was written: install what is missing above, then run\n'
    printf 'handoff init again and it picks up from there.\n'
  else
    printf '\nsetup: done\n'
    printf '\nnext:\n'
    printf '  1. write a brief: Scope:, Read only:, Acceptance: (see examples/task.md)\n'
    printf '  2. handoff doctor          then   handoff .handoff/task.md\n'
    printf '  3. handoff                 the interface (tab 2 manages workers)\n'
  fi
}

init_wizard() {
  local force="${1:-0}" json="${2:-0}"
  WIZ_FORCE="$force"
  WIZ_JSON="$json"
  WIZ_REPO="$(git rev-parse --show-toplevel 2>/dev/null || true)"
  wiz_reload

  wiz_welcome
  local rc=0
  wiz_diagnostics || rc=$?
  if [[ "$rc" -eq 2 ]]; then
    wiz_summary "$json" blocked
    return 3
  fi
  if wiz_stopped; then
    wiz_summary "$json" stopped
    return 0
  fi

  wiz_claude
  wiz_repo_files
  # Each step may stop on `q` or on a pipe that ran out; the check is here as
  # well as in the steps, so a stop in any of them cannot reach the mark below
  # and claim this machine is set up.
  local step
  for step in wiz_workers wiz_defaults wiz_allowances wiz_safety; do
    "$step" || true
    if wiz_stopped; then
      wiz_summary "$json" stopped
      return 0
    fi
  done
  init_finish "$json"
  return $?
}

# init_finish: step 7 and the mark, on their own. The wizard ends with it, and so
# does any caller that wrote its own answers (the interface's setup screen) - one
# implementation of "is this machine set up", not two.
#
# doctor owns that answer. A required check that fails leaves the configuration
# written and the machine unmarked: partial configuration is useful, a false
# "set up" is not.
init_finish() { # <json 0|1>
  local json="${1:-0}" state=done
  WIZ_JSON="$json"
  WIZ_REPO="$(git rev-parse --show-toplevel 2>/dev/null || true)"
  if ! wiz_verify; then
    state=incomplete
  elif [[ -z "$WIZ_REPO" || "${WIZ_DOCTOR_WARNINGS:-0}" != "0" || ${#WIZ_FAILED[@]} -gt 0 ]]; then
    state=done-with-warnings
  fi
  if [[ "$state" == "incomplete" ]]; then
    wiz_summary "$json" "$state"
    return 3
  fi
  if ! wiz_user_cfg set setup.completed_at "$(date -u +%Y-%m-%dT%H:%M:%SZ)"; then
    # The one write the state depends on. If it fails, setup did not finish and
    # saying otherwise would be the same false claim in a different place.
    wiz_summary "$json" incomplete
    return 3
  fi
  wiz_summary "$json" "$state"
  return 0
}

# --- the first run -----------------------------------------------------------

# setup_complete is the one fact that makes the wizard automatic: the machine has
# been through it once. It says nothing about this repo, which has its own file.
setup_complete() {
  [[ -f "$USER_CONFIG" ]] || return 1
  [[ -n "$(jq -r '.setup.completed_at // empty' "$USER_CONFIG" 2>/dev/null || true)" ]]
}

# Before the interface opens, on the first run and only then. A person who has
# never set this machine up should not land in a screen that reads `missing →
# handoff init`; and anyone else — a pipe, a dump, a script, CI — is left alone.
#
# The interface's own setup screen is the first choice, because that is where a
# person at a terminal is going anyway. Without python3 (or without the TUI) the
# line-based wizard is the same interview, so the fallback asks the same things.
first_run_pending() {
  [[ "${HANDOFF_SKIP_WIZARD:-0}" == "1" ]] && return 1
  [[ -t 0 && -t 1 ]] || return 1
  setup_complete && return 1
  return 0
}

first_run_setup() {
  first_run_pending || return 0
  if command -v python3 >/dev/null 2>&1 && [[ -x "$BIN_DIR/handoff-tui" ]]; then
    # --first-run opens on the wizard and stays in it afterwards, so the
    # interface is drawn by the same curses session: a second terminal setup
    # (and a second chance to lose a keystroke) is not worth having. exec for
    # the same reason — the caller has nothing left to do.
    exec "$BIN_DIR/handoff-tui" --first-run
  fi
  printf 'this machine has not been set up yet: a few questions first.\n'
  cmd_init --wizard || true
  return 0
}
