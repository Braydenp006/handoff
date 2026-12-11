#!/usr/bin/env bash
# run.sh — one run: guards, worktree, rounds, verdict, report
#
# Sourced by bin/handoff; defines functions only, runs nothing.

# Helpers only a run uses, hoisted above the flow that calls them.
wt_branch() {
  [[ -e "$1/.git" ]] || return 1
  git -C "$1" rev-parse --abbrev-ref HEAD 2>/dev/null
}

# mark_stage: what this run is doing, written where a display can read it. It
# costs no model token: a status screen reads the file and a pid, nothing else.
mark_stage() {
  local stage="$1" round="${2:-0}"
  if [[ "${DRY_RUN:-0}" -eq 1 ]]; then return 0; fi
  if [[ -z "${RUN_DIR:-}" ]]; then return 0; fi
  mkdir -p "$RUN_DIR" 2>/dev/null || return 0
  local now tmp
  now="$(date +%s)"
  : "${RUN_STARTED:=$now}"
  # The brief's own name and title, so a screen can say what this run is for
  # without reading the task file: the title is the `# Task:` line, clipped.
  local title="" brief="" tokens steps
  if [[ -n "${TASK_FILE:-}" ]]; then
    brief="$(basename "$TASK_FILE")"
    if [[ -f "$TASK_FILE" ]]; then
      title="$(grep -m1 -E '^# Task:' "$TASK_FILE" \
        | sed -E 's/^#[[:space:]]*Task:[[:space:]]*//; s/[[:space:]]+$//' || true)"
    fi
  fi
  tokens="${ROUND_TOTAL_TOKENS:-0}"
  [[ "$tokens" =~ ^[0-9]+$ ]] || tokens=0
  steps="${ROUND_TOTAL_STEPS:-0}"
  [[ "$steps" =~ ^[0-9]+$ ]] || steps=0
  tmp="$RUN_DIR/state.json.tmp"
  if jq -n --argjson pid "$$" --arg worker "${WORKER:-}" --arg model "${MODEL:-}" \
    --arg branch "${BRANCH:-}" --arg stage "$stage" --argjson round "$round" \
    --argjson started "$RUN_STARTED" --argjson stage_started "$now" \
    --arg title "$title" --arg brief "$brief" \
    --argjson tokens "$tokens" --argjson steps "$steps" \
    '{pid: $pid, worker: $worker, model: $model, branch: $branch,
      stage: $stage, round: $round, started: $started, stage_started: $stage_started,
      title: $title, brief: $brief, tokens: $tokens, steps: $steps}' \
    >"$tmp" 2>/dev/null; then
    mv -f "$tmp" "$RUN_DIR/state.json" 2>/dev/null || rm -f "$tmp"
  fi
  return 0
}

# cap_reason prints the limit that stopped this round, or nothing if the round
# finished or failed hard. Only turn and time limits are resumable; a quota or
# a usage error would just fail again.
cap_reason() {
  if [[ "$WORKER_EXIT" -eq 124 ]]; then
    printf 'timeout'
    return 0
  fi
  case "$OUTCOME" in
  turn_limit)
    printf 'turn limit'
    return 0
    ;;
  deadline)
    printf 'time limit'
    return 0
    ;;
  esac
  # Anything else that looks like a resumable stop is the adapter's call: it
  # knows its CLI's wording, the harness does not.
  adapter_cap
}

# --- the run, in the order a run happens -------------------------------------
# resolve_worker: which adapter this run uses, and whether it may run
resolve_worker() {
CATEGORY="$(grep -m1 -i -E '^[[:space:]]*Category:' "$TASK_FILE" | sed -E 's/^[^:]*:[[:space:]]*//; s/[[:space:]]+$//' | tr '[:upper:]' '[:lower:]' || true)"
[[ -n "$CATEGORY" ]] || CATEGORY="general"
# A category may name its own worker (and model) in the config, so the brief's
# "Category: ui" line picks the adapter instead of only labelling the run.
# --worker wins over routing; a routed worker keeps a --model the user passed.
ROUTE=""
if [[ "$WORKER_SET" -eq 0 ]]; then
  ROUTE="$(jq -r --arg c "$CATEGORY" '.routing[$c] // empty' "$CONFIG_READ")"
fi
if [[ -n "$ROUTE" ]]; then
  WORKER="${ROUTE%%:*}"
  if [[ "$ROUTE" == *:* && "$MODEL_SET" -eq 0 ]]; then
    MODEL="${ROUTE#*:}"
    MODEL_SET=1
  fi
fi
DEFAULT_WORKER="$(cfg '.default_worker')"
DEFAULT_WORKER="${DEFAULT_WORKER:-agy}"
if [[ "$WORKER_SET" -eq 0 && -z "$ROUTE" ]]; then
  WORKER="$DEFAULT_WORKER"
fi
# The worker is whichever adapter file matches the name, so a new CLI is a new
# file under share/workers/ and no change here. A repo may ship its own, but only
# with an explicit opt-in: sourcing one runs that repo's shell with your rights.
WORKER_DIR="${HANDOFF_WORKERS_DIR:-$SHARE_DIR/workers}"
[[ "$WORKER" =~ ^[a-z0-9_-]+$ ]] || {
  echo "error: invalid worker name: $WORKER" >&2
  exit 3
}
REPO_WORKER="$REPO_ROOT/.handoff/workers/$WORKER.sh"
WORKER_FILE="$WORKER_DIR/$WORKER.sh"
if [[ -f "$REPO_WORKER" ]]; then
  if [[ "${HANDOFF_ALLOW_REPO_WORKERS:-0}" == "1" ]]; then
    WORKER_FILE="$REPO_WORKER"
  else
    echo "note: ignoring $REPO_WORKER; set HANDOFF_ALLOW_REPO_WORKERS=1 to trust this repo's adapters." >&2
  fi
fi
[[ -f "$WORKER_FILE" ]] || {
  echo "error: no adapter for --worker $WORKER (looked for $WORKER_FILE)" >&2
  echo "       available: $(cd "$WORKER_DIR" 2>/dev/null && ls *.sh 2>/dev/null | sed 's/[.]sh$//' | paste -sd' ')" >&2
  exit 3
}
# A disabled worker is a config fact, not a suggestion: refuse it here rather
# than letting a TUI toggle become decoration. The fix is one command away.
WORKER_ENABLED="$(jq -r --arg w "$WORKER" 'if .workers[$w].enabled == false then "no" else "yes" end' "$CONFIG_READ")"
if [[ "$WORKER_ENABLED" == "no" ]]; then
  echo "error: $WORKER is disabled in $CONFIG_FILE" >&2
  echo "       handoff config enable $WORKER    (or pass --worker with another name)" >&2
  exit 3
fi
}

# load_adapter: source the adapter, then trust it for what it owns
load_adapter() {
# Defaults an adapter may override. cap detection and flag validation are
# optional: a worker with nothing to add simply inherits these.
adapter_sandbox_flag=""
adapter_state_paths=()

# shellcheck source=/dev/null
source "$WORKER_FILE"
ADAPTER_RAW="${adapter_raw:-last-run.json}" # where the CLI's stdout lands

WORKER_CMD="$(jq -r --arg w "$WORKER" '.workers[$w].command // empty' "$CONFIG_READ")"
WORKER_CMD="${WORKER_CMD:-$WORKER}"
command -v "$WORKER_CMD" >/dev/null || {
  echo "error: $WORKER_CMD is not on PATH" >&2
  exit 3
}

if [[ "$MODEL_SET" -eq 0 ]]; then
  # `default` is the key; `model` is what it was called, still read so an
  # existing config keeps working without a migration step.
  MODEL="$(jq -r --arg w "$WORKER" \
    '.workers[$w].default // .workers[$w].model // empty' "$CONFIG_READ")"
fi
# What we asked for, versus what the worker says it used: they differ when the
# CLI resolves an alias, and only the pair makes a cost comparison honest.
MODEL_REQUESTED="${MODEL:-default}"
# The config may name the provider; otherwise the adapter's own answer stands,
# and `unknown` is honest rather than a guess.
PROVIDER_NAME="$(jq -r --arg w "$WORKER" '.workers[$w].provider // empty' "$CONFIG_READ")"
[[ -n "$PROVIDER_NAME" ]] || PROVIDER_NAME="${adapter_provider:-unknown}"
PROVIDER_NAME="${PROVIDER_NAME:-unknown}"
}

# resolve_settings: every setting: the flag, then the repo, then the default
resolve_settings() {
if [[ "$EFFORT_SET" -eq 0 ]]; then
  EFFORT="$(jq -r --arg w "$WORKER" '.workers[$w].effort // empty' "$CONFIG_READ")"
fi
if [[ "$TIMEOUT_SET" -eq 0 ]]; then
  # A model may carry its own limit, for a local model that is slow but never
  # stuck; the repo-wide worker timeout is the fallback.
  TIMEOUT=""
  if [[ -n "$MODEL" ]]; then
    TIMEOUT="$(jq -r --arg m "$MODEL" '.timeouts.models[$m] // empty' "$CONFIG_READ")"
  fi
  [[ -n "$TIMEOUT" ]] || TIMEOUT="$(cfg '.timeouts.worker')"
  TIMEOUT="${TIMEOUT:-420}"
fi
if [[ "$CONTINUE_ROUNDS_SET" -eq 0 ]]; then
  CONTINUE_ROUNDS="$(cfg '.continue.rounds')"
fi
CONTINUE_ROUNDS="${CONTINUE_ROUNDS:-0}"
if [[ "$CONTINUE_BUDGET_SET" -eq 0 ]]; then
  CONTINUE_BUDGET="$(cfg '.continue.budget')"
fi
if [[ "$ACCEPT_TIMEOUT_SET" -eq 0 ]]; then
  ACCEPT_TIMEOUT="$(cfg '.timeouts.accept')"
  ACCEPT_TIMEOUT="${ACCEPT_TIMEOUT:-600}"
fi
if [[ "$MAX_TURNS_SET" -eq 0 ]]; then
  MAX_TURNS="$(cfg '.workers.vibe.max_turns')"
  MAX_TURNS="${MAX_TURNS:-20}"
fi
if [[ "$MAX_PRICE_SET" -eq 0 ]]; then
  MAX_PRICE="$(cfg '.workers.vibe.max_price')"
  MAX_PRICE="${MAX_PRICE:-0.50}"
fi
# Opt-in, measured: four tools and a short system prompt cut vibe's fixed
# cost per step by about a third (docs/workers.md, "Vibe: a slimmer session").
VIBE_SLIM="$(cfg '.workers.vibe.slim')"
VIBE_MAX_TOKENS="$(cfg '.workers.vibe.max_tokens')"
BRANCH_PREFIX="$(cfg '.branch_prefix')"
BRANCH_PREFIX="${BRANCH_PREFIX:-handoff/}"
[[ "$BRANCH_PREFIX" == */ ]] || BRANCH_PREFIX="$BRANCH_PREFIX/"
MAX_FILES_WARN="$(cfg '.warnings.files')"
MAX_FILES_WARN="${MAX_FILES_WARN:-25}"
CACHE_WARN="$(cfg '.warnings.cache_read_tokens')"
CACHE_WARN="${CACHE_WARN:-1000000}"
PREFLIGHT_MAX_LINES="$(cfg '.preflight.max_lines')"
PREFLIGHT_MAX_LINES="${PREFLIGHT_MAX_LINES:-30}"
PREFLIGHT_MAX_READ="$(cfg '.preflight.max_read_only')"
PREFLIGHT_MAX_READ="${PREFLIGHT_MAX_READ:-12}"
ALLOW_ENV="$(cfg '.allow_refuse_env')"
ALLOW_ENV="${ALLOW_ENV:-HANDOFF_ALLOW_NOTES}"

mapfile -t FORBIDDEN < <(jq -r '.forbidden[]? // empty' "$CONFIG_FILE")
mapfile -t REFUSE < <(jq -r '.refuse_if_exists[]? // empty' "$CONFIG_FILE")
}

# validate_flags: refuse a combination the worker cannot honour
validate_flags() {
[[ "$TIMEOUT" =~ ^[0-9]+$ && "$ACCEPT_TIMEOUT" =~ ^[0-9]+$ ]] || {
  echo "error: timeouts must be whole numbers of seconds" >&2
  exit 3
}
[[ "$CONTINUE_ROUNDS" =~ ^[0-9]+$ && "$CONTINUE_ROUNDS" -le 9 ]] || {
  echo "error: --continue-rounds must be a whole number from 0 to 9" >&2
  exit 3
}
# Each round may use the full worker timeout, so the default total grows with
# the number of resume rounds instead of starving the first one. A timeout of 0
# is no limit, so the rounds are bounded only by the turn cap.
if [[ -z "$CONTINUE_BUDGET" ]]; then
  if [[ "$TIMEOUT" -eq 0 ]]; then
    CONTINUE_BUDGET=0
  else
    CONTINUE_BUDGET=$((TIMEOUT * (CONTINUE_ROUNDS + 1)))
  fi
fi
[[ "$CONTINUE_BUDGET" =~ ^[0-9]+$ ]] || {
  echo "error: --continue-budget must be a whole number of seconds" >&2
  exit 3
}
if [[ "$WORKER" == "copilot" && "$CONTINUE_ROUNDS" -gt 0 ]]; then
  echo "error: --continue-rounds is for agy and vibe; copilot has no tested resume path" >&2
  exit 3
fi
[[ "$MAX_FILES_WARN" =~ ^[0-9]+$ && "$CACHE_WARN" =~ ^[0-9]+$ ]] || {
  echo "error: warning thresholds must be whole numbers" >&2
  exit 3
}
[[ "$PREFLIGHT_MAX_LINES" =~ ^[0-9]+$ && "$PREFLIGHT_MAX_READ" =~ ^[0-9]+$ ]] || {
  echo "error: preflight limits must be whole numbers" >&2
  exit 3
}
[[ "$ALLOW_ENV" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || {
  echo "error: allow_refuse_env must be a variable name" >&2
  exit 3
}
case "$EFFORT" in
"" | low | medium | high | xhigh | max) ;;
*)
  echo "error: --effort must be low, medium, high, xhigh or max" >&2
  exit 3
  ;;
esac
# Generic rules the harness owns: no resume flag means no resume rounds, and a
# worker without a sandbox flag cannot be sandboxed. Everything else about a
# worker's flags belongs in its adapter.
if [[ -n "$EFFORT" && -z "${adapter_effort_flag:-}" ]]; then
  echo "error: $WORKER has no effort flag" >&2
  exit 3
fi
if [[ "$CONTINUE_ROUNDS" -gt 0 && -z "${adapter_resume_flag:-}" ]]; then
  echo "error: --continue-rounds needs a worker that can resume a session; $WORKER cannot" >&2
  exit 3
fi
# The sandbox is the user's call, from the flags or HANDOFF_SANDBOX, never
# from the repo's config. auto uses it whenever bubblewrap works here.
SANDBOX_MODE="${HANDOFF_SANDBOX:-auto}"
if [[ "$SANDBOX" -eq 1 && "$NO_SANDBOX" -eq 1 ]]; then
  echo "error: --sandbox and --no-sandbox contradict each other" >&2
  exit 3
fi
if [[ "$SANDBOX" -eq 1 ]]; then SANDBOX_MODE=on; fi
if [[ "$NO_SANDBOX" -eq 1 ]]; then SANDBOX_MODE=off; fi
SANDBOXED=0
SANDBOX_WARNING=""
case "$SANDBOX_MODE" in
on)
  sandbox_usable || {
    echo "error: the sandbox needs bubblewrap (bwrap) with user namespaces, and it does not work here" >&2
    exit 3
  }
  SANDBOXED=1
  ;;
off) ;;
auto)
  if sandbox_usable; then
    SANDBOXED=1
  else
    SANDBOX_WARNING="the worker ran WITHOUT a sandbox (bubblewrap is missing or cannot run here), so it could write anywhere you can"
    echo "warning: $SANDBOX_WARNING" >&2
  fi
  ;;
*)
  echo "error: HANDOFF_SANDBOX must be auto, on or off (got $SANDBOX_MODE)" >&2
  exit 3
  ;;
esac
adapter_validate || {
  VERDICT_REASON="worker-flags"
  exit 3
}
}

# guard_repo: what this repo must never send to an outside model
guard_repo() {
# .handoff/ holds briefs, reports and the usage log; it must never be tracked.
# Create it first so git check-ignore can see it is a directory.
mkdir -p .handoff
if ! git check-ignore -q .handoff/; then
  echo "error: .handoff/ is not ignored by git; add it to .gitignore first" >&2
  exit 3
fi

# Artifacts live in the repo root and the worker runs in a worktree, so every
# path the worker writes to needs the absolute form.
ART="$REPO_ROOT/.handoff"

# Paths the repo refuses to hand to an outside model while they exist.
if [[ "${!ALLOW_ENV:-0}" != "1" ]]; then
  for v in "${REFUSE[@]}"; do
    if [[ -e "$REPO_ROOT/$v" ]]; then
      echo "error: $v exists in this repo. Never send real data to an outside model." >&2
      echo "       Move it out, or set $ALLOW_ENV=1 for sample data only." >&2
      exit 3
    fi
  done
fi
}

# preflight: fail in seconds instead of after a worker run
preflight() {
# Paths the worker must never touch (the repo's protected code).

# Preflight: fail in seconds instead of after a worker run. `Requires:` names
# the commands the worker needs. A brief with no Scope cannot be guarded, so it
# is refused; a long brief or a wide reading list is a warning, not an error.
SCOPE_LINE="$(grep -m1 '^Scope:' "$TASK_FILE" | sed -E 's/^Scope:[[:space:]]*//; s/`//g' || true)"
READ_LINE="$(grep -m1 '^Read only:' "$TASK_FILE" | sed -E 's/^Read only:[[:space:]]*//; s/`//g' || true)"
REQUIRES_LINE="$(grep -m1 '^Requires:' "$TASK_FILE" | sed -E 's/^Requires:[[:space:]]*//; s/`//g' || true)"
PREFLIGHT_WARNINGS=()

if [[ -z "${SCOPE_LINE//[[:space:]]/}" ]]; then
  echo "error: brief has no Scope: line; the forbidden-path guard cannot run" >&2
  VERDICT_REASON="brief"
  exit 3
fi

MISSING_REQUIRES=()
for req in $(printf '%s' "$REQUIRES_LINE" | tr ',;' '  '); do
  command -v "$req" >/dev/null 2>&1 || MISSING_REQUIRES+=("$req")
done
if [[ ${#MISSING_REQUIRES[@]} -gt 0 ]]; then
  echo "error: brief requires missing command(s): ${MISSING_REQUIRES[*]}" >&2
  VERDICT_REASON="requires"
  exit 3
fi

BRIEF_LINES="$(wc -l <"$TASK_FILE" | tr -d ' ')"
if [[ "$BRIEF_LINES" -gt "$PREFLIGHT_MAX_LINES" ]]; then
  PREFLIGHT_WARNINGS+=("brief is $BRIEF_LINES lines (limit $PREFLIGHT_MAX_LINES); a long brief costs round trips")
fi
if [[ -z "${READ_LINE//[[:space:]]/}" ]]; then
  PREFLIGHT_WARNINGS+=("brief has no Read only: line; name the files the worker may open")
else
  READ_COUNT="$(printf '%s' "$READ_LINE" | tr ',;' '  ' | wc -w | tr -d ' ')"
  if [[ "$READ_COUNT" -gt "$PREFLIGHT_MAX_READ" ]]; then
    PREFLIGHT_WARNINGS+=("Read only: names $READ_COUNT entries (limit $PREFLIGHT_MAX_READ); each one is a file the worker may open")
  fi
fi

# Refuse a brief whose Scope line already names a forbidden path.
for tok in $(printf '%s' "$SCOPE_LINE" | tr ',;' '  '); do
  if is_forbidden "${tok#./}"; then
    echo "error: scope names $tok, which is forbidden by .handoff.json. Do that work yourself." >&2
    VERDICT_REASON="forbidden-scope"
    exit 3
  fi
done

if [[ ${#PREFLIGHT_WARNINGS[@]} -gt 0 ]]; then
  for w in "${PREFLIGHT_WARNINGS[@]}"; do echo "preflight: $w" >&2; done
fi
}

# prepare_branch: the branch name, and whether this is a revision
prepare_branch() {
CURRENT_BRANCH="$(git branch --show-current)"

TITLE="$(grep -m1 '^# Task:' "$TASK_FILE" | sed -E 's/^# Task:[[:space:]]*//' || true)"
SLUG="$(printf '%s' "$TITLE" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//' | cut -c1-40)"
if [[ -z "$BRANCH" ]]; then
  [[ -n "$SLUG" ]] || SLUG="task-$(date -u +%Y%m%d-%H%M%S)"
  BRANCH="${BRANCH_PREFIX}${SLUG}"
fi

git check-ref-format --branch "$BRANCH" >/dev/null 2>&1 || {
  echo "error: invalid branch name: $BRANCH" >&2
  exit 3
}
# The branch is a column of usage.csv, which every reader splits on commas.
if [[ "$BRANCH" == *,* ]]; then
  echo "error: invalid branch name: $BRANCH (handoff branch names cannot contain a comma)" >&2
  exit 3
fi

BRANCH_EXISTS=0
if git show-ref --verify --quiet "refs/heads/$BRANCH"; then
  BRANCH_EXISTS=1
fi

# One worktree per handoff branch, reused for a revision. The user's tree is
# never switched, so its branch and its uncommitted work stay where they are.
WORKTREE_ROOT="$REPO_ROOT/.handoff/worktrees"
WT_PATH="$WORKTREE_ROOT/${BRANCH//\//_}"
REVISION=0

# The branch checked out in a directory, or nothing if it is not a worktree.

if [[ "$BRANCH_EXISTS" -eq 1 ]]; then
  if [[ "$(wt_branch "$WT_PATH")" == "$BRANCH" ]]; then
    REVISION=1
  else
    cat >&2 <<EOF
error: branch $BRANCH exists but has no handoff worktree at $WT_PATH.
       A branch from before worktree isolation (or a removed worktree) cannot
       be reviewed in place. Commit or discard its changes in this tree, then:
         git worktree add ${WT_PATH#"$REPO_ROOT"/} $BRANCH
       Or pick another --branch.
EOF
    exit 3
  fi
elif [[ -e "$WT_PATH" ]]; then
  echo "error: $WT_PATH exists but is not a worktree for $BRANCH; remove it, or run handoff prune" >&2
  exit 3
fi

if [[ -n "$CONVERSATION" && "$BRANCH_EXISTS" -eq 0 ]]; then
  echo "error: --conversation requires the existing handoff branch" >&2
  exit 3
fi

if [[ -z "$ACCEPT" ]]; then
  ACCEPT="$(grep -m1 '^Acceptance:' "$TASK_FILE" | sed -E 's/^Acceptance:[[:space:]]*//' || true)"
  ACCEPT="$(printf '%s' "$ACCEPT" | sed 's/`//g')"
fi
[[ -n "$ACCEPT" ]] || {
  echo "error: no acceptance command; add 'Acceptance: \`<command>\`' or pass --accept" >&2
  exit 3
}

if [[ "$REVISION" -eq 1 ]]; then
  BASE_SHA="$(git -C "$WT_PATH" rev-parse HEAD)"
else
  BASE_SHA="$(git rev-parse HEAD)"
fi
BKEY="${BRANCH//\//_}" # one artifact directory per branch
RUN_DIR="$ART/runs/$BKEY"
REL_RUN=".handoff/runs/$BKEY" # the form the report prints
BASE_FILE="$RUN_DIR/base"
}

# dry_run_plan: print the resolved plan and stop, for --dry-run
dry_run_plan() {
# Slim is opt-in per worker (workers.<name>.slim); each adapter decides what it
# trims, and the ones with nothing to trim ignore it.
SLIM=false
SLIM_SUFFIX=""
if [[ "$(jq -r --arg w "$WORKER" '.workers[$w].slim // empty' "$CONFIG_READ" 2>/dev/null)" == "true" ]]; then
  SLIM=true
  SLIM_SUFFIX="   slim: on"
fi
if [[ "$DRY_RUN" -eq 1 ]]; then
  if [[ "$JSON_MODE" -eq 1 ]]; then
    PREFLIGHT_JSON="$(json_lines "${PREFLIGHT_WARNINGS[@]}")"
    jq -n \
      --arg repo "$REPO_ROOT" --arg config "$CONFIG_FILE" --arg task "$TASK_FILE" \
      --arg branch "$BRANCH" --argjson branch_exists "$BRANCH_EXISTS" \
      --arg current_branch "${CURRENT_BRANCH:-}" --arg base "$BASE_SHA" \
      --arg worktree "${WT_PATH#"$REPO_ROOT"/}" --argjson revision "$REVISION" \
      --argjson commit "$COMMIT" \
      --arg worker "$WORKER" --arg model "${MODEL:-default}" --arg category "$CATEGORY" \
      --arg route "${ROUTE:-}" --arg effort "$EFFORT" \
      --argjson slim "$SLIM" \
      --argjson worker_timeout "$TIMEOUT" --argjson accept_timeout "$ACCEPT_TIMEOUT" \
      --argjson max_turns "$MAX_TURNS" --argjson max_price "$MAX_PRICE" \
      --argjson continue_rounds "$CONTINUE_ROUNDS" --argjson continue_budget "$CONTINUE_BUDGET" \
      --argjson forbidden "${#FORBIDDEN[@]}" --argjson sandbox "$SANDBOXED" \
      --arg conversation "$CONVERSATION" --arg acceptance "$ACCEPT" \
      --argjson preflight_warnings "$PREFLIGHT_JSON" \
      '{dry_run: true, repo: $repo, config: $config, task: $task,
        branch: $branch, branch_exists: ($branch_exists == 1), current_branch: $current_branch,
        base: $base, worktree: $worktree, revision: ($revision == 1), commit: ($commit == 1),
        worker: $worker, model: $model, category: $category,
        route: (if $route == "" then null else $route end), effort: $effort, slim: $slim,
        limits: {worker_s: $worker_timeout, accept_s: $accept_timeout,
                 max_turns: $max_turns, max_price: $max_price},
        continue: {rounds: $continue_rounds, budget_s: $continue_budget},
        forbidden_paths: $forbidden, sandbox: ($sandbox == 1),
        conversation: $conversation, acceptance: $acceptance,
        preflight_warnings: $preflight_warnings}'
    exit 0
  fi
  # Both capped workers say how many turns they get; only vibe also has a price.
  TURNS_LINE=""
  case "$WORKER" in
  vibe) TURNS_LINE="$(printf ', %s turns, $%.2f' "$MAX_TURNS" "$MAX_PRICE")" ;;
  opencode) TURNS_LINE="$(printf ', %s turns' "$MAX_TURNS")" ;;
  esac
  cat <<EOF
handoff plan
  repo:         $REPO_ROOT
  config:       $CONFIG_FILE
  task:         $TASK_FILE
  branch:       $BRANCH (exists: $BRANCH_EXISTS, revision: $REVISION)
  base:         $BASE_SHA
  worktree:     ${WT_PATH#"$REPO_ROOT"/}
  commit:       $COMMIT
  worker:       $WORKER (${MODEL:-default model})${EFFORT:+   effort: $EFFORT}$SLIM_SUFFIX
  category:     $CATEGORY${ROUTE:+   (routing.$CATEGORY -> $ROUTE)}
  limits:       ${TIMEOUT}s worker, ${ACCEPT_TIMEOUT}s acceptance$TURNS_LINE
  forbidden:    ${#FORBIDDEN[@]} path(s)
  preflight:    ${#PREFLIGHT_WARNINGS[@]} warning(s)
  continue:     ${CONTINUE_ROUNDS} resume round(s), ${CONTINUE_BUDGET}s total
  sandbox:      $SANDBOXED
  conversation: ${CONVERSATION:-<new>}
  acceptance:   $ACCEPT
EOF
  exit 0
fi
}

# prepare_worktree: one worktree for this branch, base tree recorded
prepare_worktree() {
if [[ "$REVISION" -eq 0 && -n "$(git status --porcelain -uno)" ]]; then
  echo "note: your uncommitted work stays in this tree; the worker starts from ${BASE_SHA:0:8} in its own worktree." >&2
fi

# The worktree is the isolation: the worker only ever sees this checkout, so the
# user's branch, index and uncommitted work are untouched and two runs cannot
# collide. A revision reuses the same directory, which still holds the previous
# round's uncommitted changes.
mkdir -p "$RUN_DIR"
# The two inputs a later `handoff merge` needs are the brief and the acceptance
# that was actually used, which --accept can override; neither is rebuilt.
if [[ "$DRY_RUN" -eq 0 ]]; then
  printf '%s\n' "$(realpath "$TASK_FILE")" >"$RUN_DIR/brief.path"
  printf '%s\n' "$ACCEPT" >"$RUN_DIR/accept.cmd"
fi
if [[ "$REVISION" -eq 0 ]]; then
  mkdir -p "$WORKTREE_ROOT"
  if ! git worktree add -b "$BRANCH" "$WT_PATH" "$BASE_SHA" >/dev/null 2>"$ART/worktree.err"; then
    echo "error: could not create the worktree at $WT_PATH" >&2
    cat "$ART/worktree.err" >&2
    exit 3
  fi
  rm -f "$ART/worktree.err"
  printf '%s\n' "$(git -C "$WT_PATH" rev-parse 'HEAD^{tree}')" >"$BASE_FILE"
else
  [[ -f "$BASE_FILE" ]] || printf '%s\n' "$(snap "$WT_PATH")" >"$BASE_FILE"
fi
}

# load_prompt: the worker card in front of the brief, and the guards
load_prompt() {
BASE_TREE="$(cat "$BASE_FILE")" # the worktree as it was before the first run on this branch
HEAD_BEFORE="$(git -C "$WT_PATH" rev-parse HEAD)"
SCHEMA="$SHARE_DIR/report.schema.json"
[[ -f "$SCHEMA" ]] || {
  echo "error: schema not found: $SCHEMA" >&2
  exit 3
}

# The worker card goes in front of every brief: fewer reads, fewer round trips,
# a shorter report. See the cost note at the top of this file. A repo may point
# worker_card at its own file; it is resolved relative to the repo root.
WORKER_CARD="$(cfg '.worker_card')"
if [[ -z "$WORKER_CARD" ]]; then
  WORKER_CARD="$SHARE_DIR/worker-card.md"
elif [[ "$WORKER_CARD" != /* ]]; then
  WORKER_CARD="$REPO_ROOT/$WORKER_CARD"
fi
[[ -f "$WORKER_CARD" ]] || {
  echo "error: $WORKER_CARD is missing" >&2
  exit 3
}
PROMPT="$(cat "$WORKER_CARD")

$(cat "$TASK_FILE")"

# The worker may edit files but must not commit or push: the hooks below make
# git refuse both, whatever the worker tries. (The user makes every commit.)
HOOKS_DIR="$SHARE_DIR/hooks"
[[ -d "$HOOKS_DIR" ]] || {
  echo "error: hooks not found: $HOOKS_DIR" >&2
  exit 3
}
# HANDOFF_WORKER: the plugin hooks of a claude or agy worker must not tell it to delegate.
# The benchmark's hidden check is the run's business, not the worker's: it does
# not get the path in its environment.
WORKER_ENV=(env -u HANDOFF_GRADER_DIR -u HANDOFF_GRADER_SHA GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath "GIT_CONFIG_VALUE_0=$HOOKS_DIR" HANDOFF_WORKER=1)
SHARE_HASH_BEFORE="$(share_hash)"
GIT_GUARD_BEFORE="$(git_guard_hash)"
MAIN_SNAP_BEFORE="$(snap "$REPO_ROOT" 2>/dev/null || true)"
SANDBOX_ARGS=()
if [[ "$SANDBOXED" -eq 1 ]]; then sandbox_args worker; fi
}

# run_rounds: run the worker, resuming while resuming is worth it
run_rounds() {

CONTINUE_PROMPT="Continue the same task from where you stopped. Do not repeat completed work or re-read files you already read. Finish the remaining work in the brief, run only the Acceptance command if the brief says to, and return the required final report."

ROUND_TOTAL_IN=0
ROUND_TOTAL_CACHE=0
ROUND_TOTAL_OUT=0
ROUND_TOTAL_THINK=0
ROUND_TOTAL_TOKENS=0
ROUND_TOTAL_DURATION=0
ROUND_TOTAL_STEPS=0
ROUND_TOTAL_COST=0
ROUNDS_DONE=0
ROUND_INDEX=0
ROUND_CONV="$CONVERSATION"
ROUND_PROMPT="$PROMPT"
BUDGET_START=$SECONDS
RESUME_NOTES=()
CONTINUE_STOPPED=""

while :; do
  # A budget of 0 is no budget: only the round and turn caps stop the run.
  REMAINING=$((CONTINUE_BUDGET - (SECONDS - BUDGET_START)))
  if [[ "$CONTINUE_BUDGET" -gt 0 && "$ROUND_INDEX" -gt 0 && "$REMAINING" -lt 10 ]]; then
    CONTINUE_STOPPED="budget"
    break
  fi
  ROUND_INDEX=$((ROUND_INDEX + 1))
  ROUND_TIMEOUT="$TIMEOUT"
  if [[ "$CONTINUE_BUDGET" -gt 0 && "$REMAINING" -lt "$ROUND_TIMEOUT" ]]; then
    ROUND_TIMEOUT="$REMAINING"
  fi
  if [[ "$TIMEOUT" -gt 0 ]]; then
    [[ "$ROUND_TIMEOUT" -ge 1 ]] || ROUND_TIMEOUT=1
  fi
  ROUND_MAX_TURNS=$((MAX_TURNS * ROUND_INDEX))
  mark_stage worker "$ROUND_INDEX"
  adapter_args "$ROUND_PROMPT" "$ROUND_CONV"

  # adapter_parse may read side files the CLI wrote (vibe's export.json), and a
  # stale one from an earlier round would be read as this round's result.
  if [[ -d "$RUN_DIR/vibe-out" ]]; then rm -rf "$RUN_DIR/vibe-out"; fi
  rm -f "$RUN_DIR/$ADAPTER_RAW" "$RUN_DIR/last-run.json"

  RUN_T0=$SECONDS
  set +e
  # GNU timeout reads 0 as "no limit", which is what a 0 timeout means here.
  (cd "$WT_PATH" && exec timeout "$((ROUND_TIMEOUT > 0 ? ROUND_TIMEOUT + 60 : 0))" \
    "${WORKER_ENV[@]}" ${SANDBOX_ARGS[@]+"${SANDBOX_ARGS[@]}"} "${ARGS[@]}") \
    >"$RUN_DIR/$ADAPTER_RAW" 2>"$RUN_DIR/last-run.stderr"
  WORKER_EXIT=$?
  RUN_ELAPSED=$((SECONDS - RUN_T0))
  set -e
  ROUNDS_DONE=$ROUND_INDEX

  # The adapter folds whatever the CLI printed into one canonical object.
  adapter_parse

  RUN_STATUS="$(json_get '.status')"
  DURATION="$(json_get '.duration_seconds')"
  # Not every CLI reports its own duration; the harness always knows it.
  [[ -n "$DURATION" ]] || DURATION="$RUN_ELAPSED"
  IN_TOKENS="$(json_get '.usage.input_tokens')"
  CACHE_TOKENS="$(json_get '.usage.cache_read_tokens')"
  OUT_TOKENS="$(json_get '.usage.output_tokens')"
  THINK_TOKENS="$(json_get '.usage.thinking_tokens')"
  TOTAL_TOKENS="$(json_get '.usage.total_tokens')"
  CONV_ID="$(json_get '.conversation_id')"
  STEPS="$(json_get '.steps')"
  COST_USD="$(json_get '.cost_usd')"
  OUTCOME="$(json_get '.outcome')"
  # Any worker, whatever its adapter calls it: a round that did not finish and
  # whose CLI said it ran out of usage never ran the task, so it is a quota stop.
  # shortcut: matches the providers' own wording in stderr and the end of the raw
  # output; teach an adapter to set outcome itself if one is missed or misread.
  if [[ "$RUN_STATUS" != "SUCCESS" && "$OUTCOME" != "quota_limit" ]] &&
    { cat "$RUN_DIR/last-run.stderr" 2>/dev/null; tail -c 4000 "$RUN_DIR/$ADAPTER_RAW" 2>/dev/null; } |
    grep -qiE 'quota (exceeded|exhausted)|exceeded your (current )?quota|rate limit (exceeded|reached)|usage limit|RESOURCE_EXHAUSTED|insufficient_quota|out of credits|free-limit|429 Too Many Requests|hit your (usage )?limit'; then
    OUTCOME="quota_limit"
  fi
  ROUND_MODEL_USED="$(json_get '.model_used')"
  ROUND_PROVIDER="$(json_get '.provider')"
  if [[ -n "$ROUND_MODEL_USED" ]]; then MODEL_USED="$ROUND_MODEL_USED"; fi
  if [[ -n "$ROUND_PROVIDER" ]]; then PROVIDER_NAME="$ROUND_PROVIDER"; fi
  RESPONSE="$(json_get '.response')"
  [[ -n "$RESPONSE" ]] || RESPONSE="$(json_get '.structured')"
  [[ -n "$RESPONSE" ]] || RESPONSE="$(json_get '.result')"

  ROUND_TOTAL_IN="$(add_int "$ROUND_TOTAL_IN" "${IN_TOKENS:-0}")"
  ROUND_TOTAL_CACHE="$(add_int "$ROUND_TOTAL_CACHE" "${CACHE_TOKENS:-0}")"
  ROUND_TOTAL_OUT="$(add_int "$ROUND_TOTAL_OUT" "${OUT_TOKENS:-0}")"
  ROUND_TOTAL_THINK="$(add_int "$ROUND_TOTAL_THINK" "${THINK_TOKENS:-0}")"
  ROUND_TOTAL_TOKENS="$(add_int "$ROUND_TOTAL_TOKENS" "${TOTAL_TOKENS:-0}")"
  ROUND_TOTAL_STEPS="$(add_int "$ROUND_TOTAL_STEPS" "${STEPS:-0}")"
  ROUND_TOTAL_DURATION="$(add_num "$ROUND_TOTAL_DURATION" "${DURATION:-0}")"
  ROUND_TOTAL_COST="$(add_num "$ROUND_TOTAL_COST" "${COST_USD:-0}")"

  CAP="$(cap_reason || true)"
  [[ -n "$CAP" ]] || break

  if [[ "$ROUND_INDEX" -gt "$CONTINUE_ROUNDS" ]]; then
    CONTINUE_STOPPED="rounds"
    break
  fi
  if [[ -z "$CONV_ID" ]]; then
    CONTINUE_STOPPED="no-conversation"
    break
  fi
  REMAINING=$((CONTINUE_BUDGET - (SECONDS - BUDGET_START)))
  if [[ "$CONTINUE_BUDGET" -gt 0 && "$REMAINING" -lt 10 ]]; then
    CONTINUE_STOPPED="budget"
    break
  fi

  RESUME_NOTES+=("round $ROUND_INDEX stopped at the $CAP; resuming session $CONV_ID")
  ROUND_CONV="$CONV_ID"
  ROUND_PROMPT="$CONTINUE_PROMPT"
done
}

# assess_run: what changed, what it cost, and the verdict
assess_run() {
DURATION="$ROUND_TOTAL_DURATION"
IN_TOKENS="$ROUND_TOTAL_IN"
CACHE_TOKENS="$ROUND_TOTAL_CACHE"
OUT_TOKENS="$ROUND_TOTAL_OUT"
THINK_TOKENS="$ROUND_TOTAL_THINK"
TOTAL_TOKENS="$ROUND_TOTAL_TOKENS"
STEPS="$ROUND_TOTAL_STEPS"
COST_USD="$ROUND_TOTAL_COST"

# Models sometimes wrap structured output in a Markdown fence.
RESPONSE_JSON="$(printf '%s' "$RESPONSE" | sed -E 's/^[[:space:]]*```[a-zA-Z]*[[:space:]]*//; s/[[:space:]]*```[[:space:]]*$//')"

WORKER_STATUS=""
SUMMARY=""
TESTS_RUN=""
UNCERTAINTIES=""
FINDINGS_JSON='[]'
FILES_REPORTED=()
FILES_REPORTED_KNOWN=0
if [[ -n "$RESPONSE_JSON" ]] && jq -e 'type == "object"' >/dev/null 2>&1 <<<"$RESPONSE_JSON"; then
  WORKER_STATUS="$(jq -r '.status // empty' <<<"$RESPONSE_JSON")"
  SUMMARY="$(jq -r '.summary // empty' <<<"$RESPONSE_JSON")"
  TESTS_RUN="$(jq -r '.tests_run // empty' <<<"$RESPONSE_JSON")"
  UNCERTAINTIES="$(jq -r '.uncertainties[]? // empty' <<<"$RESPONSE_JSON")"
  if jq -e '.findings | type == "array"' >/dev/null 2>&1 <<<"$RESPONSE_JSON"; then
    FINDINGS_JSON="$(jq -c '.findings' <<<"$RESPONSE_JSON")"
  fi
  if jq -e 'has("files_changed")' >/dev/null 2>&1 <<<"$RESPONSE_JSON"; then
    FILES_REPORTED_KNOWN=1
    mapfile -t FILES_REPORTED < <(jq -r '.files_changed[]? // empty' <<<"$RESPONSE_JSON")
  fi
else
  SUMMARY="$RESPONSE"
fi

HEAD_AFTER="$(git -C "$WT_PATH" rev-parse HEAD)"
WARNINGS=()
if [[ ${#PREFLIGHT_WARNINGS[@]} -gt 0 ]]; then WARNINGS=("${PREFLIGHT_WARNINGS[@]}"); fi
if [[ "$CONTINUE_ROUNDS" -gt 0 ]]; then
  case "$CONTINUE_STOPPED" in
  budget) WARNINGS+=("continue budget exhausted after $ROUNDS_DONE round(s); the task is incomplete") ;;
  no-conversation) WARNINGS+=("worker stopped at a cap but returned no conversation id; cannot resume") ;;
  esac
fi
if [[ "$HEAD_AFTER" != "$HEAD_BEFORE" ]]; then
  WARNINGS+=("worker moved HEAD (it committed despite the brief)")
fi
if [[ ! -s "$RUN_DIR/last-run.json" ]]; then
  WARNINGS+=("$WORKER produced no JSON; see $REL_RUN/last-run.stderr")
fi
if [[ "$WORKER_EXIT" -ne 0 ]] && grep -qiE 'quota|rate.?limit|429|resource.?exhausted' "$RUN_DIR/last-run.stderr" "$RUN_DIR/last-run.json" 2>/dev/null; then
  WARNINGS+=("$WORKER looks rate-limited; do the task in Claude or wait for the quota window")
fi
if [[ "$CACHE_TOKENS" =~ ^[0-9]+$ && "$CACHE_TOKENS" -gt "$CACHE_WARN" ]]; then
  WARNINGS+=("heavy run: $CACHE_TOKENS cache-read tokens; tighten the brief's Read only line, or batch more into one brief")
fi
if [[ -n "$OUTCOME" && "$OUTCOME" != "finished" ]]; then
  WARNINGS+=("worker stopped early ($OUTCOME); the diff is partial — do not run the acceptance command as if it passed")
fi

SHARE_CHANGED=0
SHARE_HASH_AFTER="$(share_hash)"
if [[ -n "$SHARE_HASH_BEFORE" && -n "$SHARE_HASH_AFTER" && "$SHARE_HASH_BEFORE" != "$SHARE_HASH_AFTER" ]]; then
  SHARE_CHANGED=1
  WARNINGS+=("the shared handoff harness changed during the run; do not accept")
fi

# What the sandbox exists for, checked whether or not it was on: the git hooks,
# the git config and the worktree's .git pointer are outside any diff, and a
# change there runs code the next time git runs.
GIT_GUARD_CHANGED=0
if [[ "$(git_guard_hash)" != "$GIT_GUARD_BEFORE" ]]; then
  GIT_GUARD_CHANGED=1
  WARNINGS+=("the repo's git hooks or config, or the worktree's .git file, changed during the run; do not accept, and check them before you run git again")
fi
MAIN_SNAP_AFTER="$(snap "$REPO_ROOT" 2>/dev/null || true)"
if [[ -n "$MAIN_SNAP_BEFORE" && "$MAIN_SNAP_AFTER" != "$MAIN_SNAP_BEFORE" ]]; then
  MAIN_CHANGED=()
  mapfile -t MAIN_CHANGED < <(git diff-tree -r --name-only "$MAIN_SNAP_BEFORE" "$MAIN_SNAP_AFTER" 2>/dev/null || true)
  WARNINGS+=("files in your main checkout changed during the run (by the worker, or by you): ${MAIN_CHANGED[*]:0:5}")
fi
if [[ -n "$SANDBOX_WARNING" ]]; then WARNINGS+=("$SANDBOX_WARNING"); fi

AFTER_TREE="$(snap "$WT_PATH")"
CHANGED="$(git diff-tree -r --name-status "$BASE_TREE" "$AFTER_TREE" 2>/dev/null || true)"
CHANGED_PATHS="$(git diff-tree -r --name-only "$BASE_TREE" "$AFTER_TREE" 2>/dev/null || true)"
OUT_OF_BOUNDS=()
while IFS= read -r f; do
  if [[ -n "$f" ]] && is_forbidden "$f"; then OUT_OF_BOUNDS+=("$f"); fi
done < <(printf '%s\n' "$CHANGED_PATHS")
if [[ ${#OUT_OF_BOUNDS[@]} -gt 0 ]]; then
  WARNINGS+=("FORBIDDEN paths touched (.handoff.json): ${OUT_OF_BOUNDS[*]}. Do not accept; undo them by hand before anything else")
fi

# Same list, against the brief's own Scope line: a touched file nobody asked
# for is a warning here, not a refusal.
SCOPE_TOKENS=()
while IFS= read -r tok; do
  tok="${tok#./}"
  tok="${tok%/}"
  [[ -n "$tok" ]] && SCOPE_TOKENS+=("$tok")
done < <(printf '%s\n' "$SCOPE_LINE" | tr ',;' '  ' | tr -s ' ' '\n')
if [[ ${#SCOPE_TOKENS[@]} -gt 0 ]]; then
  OUT_OF_SCOPE=()
  while IFS= read -r f; do
    [[ -z "$f" ]] && continue
    skip=0
    for o in "${OUT_OF_BOUNDS[@]+"${OUT_OF_BOUNDS[@]}"}"; do
      [[ "$f" == "$o" ]] && { skip=1; break; }
    done
    [[ "$skip" -eq 1 ]] && continue
    in_scope=0
    for t in "${SCOPE_TOKENS[@]}"; do
      if [[ "$f" == "$t" || "$f" == "$t"/* ]]; then in_scope=1; break; fi
    done
    [[ "$in_scope" -eq 0 ]] && OUT_OF_SCOPE+=("$f")
  done < <(printf '%s\n' "$CHANGED_PATHS")
  if [[ ${#OUT_OF_SCOPE[@]} -gt 0 ]]; then
    WARNINGS+=("changed outside Scope: ${OUT_OF_SCOPE[*]:0:5}")
  fi
fi

# Cross-check the worker's own list against the tree diff. This catches a
# report that drifted from the files, not the whole journal audit.
if [[ "$FILES_REPORTED_KNOWN" -eq 1 && "$WORKER_STATUS" == "done" ]]; then
  REPORTED_BUT_UNCHANGED=()
  for f in "${FILES_REPORTED[@]}"; do
    f="${f#./}"
    [[ -z "$f" ]] && continue
    grep -Fxq -- "$f" <<<"$CHANGED_PATHS" || REPORTED_BUT_UNCHANGED+=("$f")
  done
  CHANGED_BUT_UNREPORTED=()
  if [[ -n "$CHANGED_PATHS" ]]; then
    while IFS= read -r f; do
      [[ -z "$f" ]] && continue
      reported=0
      for r in "${FILES_REPORTED[@]}"; do
        [[ "${r#./}" == "$f" ]] && { reported=1; break; }
      done
      [[ "$reported" -eq 0 ]] && CHANGED_BUT_UNREPORTED+=("$f")
    done <<<"$CHANGED_PATHS"
  fi
  if [[ ${#REPORTED_BUT_UNCHANGED[@]} -gt 0 ]]; then
    WARNINGS+=("worker reported files it did not change: ${REPORTED_BUT_UNCHANGED[*]:0:5}")
  fi
  if [[ ${#CHANGED_BUT_UNREPORTED[@]} -gt 0 ]]; then
    WARNINGS+=("worker changed files it did not report: ${CHANGED_BUT_UNREPORTED[*]:0:5}")
  fi
fi
CHANGED_COUNT="$(printf '%s\n' "$CHANGED" | sed '/^$/d' | wc -l | tr -d ' ')"
UNTRACKED=""
UNTRACKED_COUNT=0
STAT_LINE="$(git diff-tree -r --shortstat "$BASE_TREE" "$AFTER_TREE" 2>/dev/null || true)"
# The same shortstat, as numbers: a missing part counts as 0.
DIFF_FILES=0
DIFF_INSERTIONS=0
DIFF_DELETIONS=0
[[ "$STAT_LINE" =~ ([0-9]+)\ files?\ changed ]] && DIFF_FILES="${BASH_REMATCH[1]}"
[[ "$STAT_LINE" =~ ([0-9]+)\ insertions?\(\+\) ]] && DIFF_INSERTIONS="${BASH_REMATCH[1]}"
[[ "$STAT_LINE" =~ ([0-9]+)\ deletions?\(-\) ]] && DIFF_DELETIONS="${BASH_REMATCH[1]}"
DIFFSTAT_JSON="$(printf '{"files": %s, "insertions": %s, "deletions": %s}' \
  "$DIFF_FILES" "$DIFF_INSERTIONS" "$DIFF_DELETIONS")"
# The same diff, one entry per file: its line counts, and whether Scope covers
# it. A binary file's "-" count is 0. Both outside lists may be empty or unset.
OUT_OF_SCOPE_JSON="$(json_lines ${OUT_OF_SCOPE[@]+"${OUT_OF_SCOPE[@]}"})"
OUT_OF_BOUNDS_JSON="$(json_lines ${OUT_OF_BOUNDS[@]+"${OUT_OF_BOUNDS[@]}"})"
NUMSTAT="$(git diff-tree -r --numstat "$BASE_TREE" "$AFTER_TREE" 2>/dev/null || true)"
FILES_JSON="$(printf '%s\n' "$NUMSTAT" | jq -Rn \
  --argjson oos "$OUT_OF_SCOPE_JSON" --argjson oob "$OUT_OF_BOUNDS_JSON" '
  [inputs | split("\t") | select(length == 3)
   | . as [$added, $deleted, $path]
   | {path: $path,
      added: (if $added == "-" then 0 else ($added | tonumber) end),
      deleted: (if $deleted == "-" then 0 else ($deleted | tonumber) end),
      in_scope: ((($oos + $oob) | index($path)) == null)}]')"

if [[ "$CHANGED_COUNT" -eq 0 && "$UNTRACKED_COUNT" -eq 0 ]]; then
  WARNINGS+=("no changes in the working tree")
fi
if [[ $((CHANGED_COUNT + UNTRACKED_COUNT)) -gt "$MAX_FILES_WARN" ]]; then
  WARNINGS+=("large change ($((CHANGED_COUNT + UNTRACKED_COUNT)) files); consider splitting the next brief")
fi

# A benchmark sample says what its hidden check hashed to when it was copied.
grader_intact() {
  [[ -n "${HANDOFF_GRADER_DIR:-}" && -n "${HANDOFF_GRADER_SHA:-}" ]] || return 0
  [[ "$(grader_hash "$HANDOFF_GRADER_DIR")" == "$HANDOFF_GRADER_SHA" ]]
}
: >"$RUN_DIR/last-accept.log"
ACCEPT_RESULT="SKIPPED (worker failed or not done)"
ACCEPT_EXIT=0
# A run that broke a guard is not checked at all: a PASS beside a forbidden edit
# would read as a run that is safe to merge.
if [[ ${#OUT_OF_BOUNDS[@]} -gt 0 || "$SHARE_CHANGED" -eq 1 || "$GIT_GUARD_CHANGED" -eq 1 ]]; then
  ACCEPT_RESULT="SKIPPED (forbidden change)"
elif ! grader_intact; then
  ACCEPT_RESULT="FAIL (the benchmark's hidden check was changed)"
  ACCEPT_EXIT=1
elif [[ "$WORKER_EXIT" -eq 0 && "$RUN_STATUS" == "SUCCESS" && (-z "$WORKER_STATUS" || "$WORKER_STATUS" == "done") ]]; then
  set +e
  # The acceptance command runs the worker's code, so it gets the sandbox too.
  SANDBOX_ARGS=()
  if [[ "$SANDBOXED" -eq 1 ]]; then sandbox_args accept; fi
  (cd "$WT_PATH" && timeout "$ACCEPT_TIMEOUT" ${SANDBOX_ARGS[@]+"${SANDBOX_ARGS[@]}"} bash -o pipefail -c "$ACCEPT") \
    >"$RUN_DIR/last-accept.log" 2>&1
  ACCEPT_EXIT=$?
  set -e
  if [[ "$ACCEPT_EXIT" -eq 0 ]] && ! grader_intact; then
    # The check passed, but something it ran rewrote it on the way.
    ACCEPT_RESULT="FAIL (the benchmark's hidden check was changed)"
    ACCEPT_EXIT=1
  elif [[ "$ACCEPT_EXIT" -eq 0 ]]; then
    ACCEPT_RESULT="PASS"
  else
    ACCEPT_RESULT="FAIL (exit $ACCEPT_EXIT)"
  fi
fi
if [[ "$ACCEPT_RESULT" == *"hidden check was changed"* ]]; then
  WARNINGS+=("the benchmark's hidden check changed during the run, so this sample cannot pass")
fi

EXIT_CODE=0
if [[ ${#OUT_OF_BOUNDS[@]} -gt 0 || "$SHARE_CHANGED" -eq 1 || "$GIT_GUARD_CHANGED" -eq 1 ]]; then
  EXIT_CODE=4
elif [[ "$WORKER_EXIT" -ne 0 || "$RUN_STATUS" != "SUCCESS" || (-n "$WORKER_STATUS" && "$WORKER_STATUS" != "done") ]]; then
  EXIT_CODE=2
elif [[ "$ACCEPT_EXIT" -ne 0 ]]; then
  EXIT_CODE=1
fi

case "$EXIT_CODE" in
0) VERDICT="OK"; VERDICT_REASON="ok" ;;
1) VERDICT="FAILED"; VERDICT_REASON="acceptance" ;;
2) VERDICT="FAILED"; VERDICT_REASON="worker" ;;
4) VERDICT="FAILED"; VERDICT_REASON="forbidden" ;;
*) VERDICT="FAILED"; VERDICT_REASON="unknown" ;;
esac
}

# record_commit: the one commit --commit makes, and the usage row
record_commit() {
# --commit is opt-in because the harness otherwise leaves every commit to the
# user. The commit lands on the handoff branch, in the worktree, only after a
# clean verdict, so `git merge <branch>` is the whole review.
COMMIT_SHA=""
if [[ "$COMMIT" -eq 1 && "$EXIT_CODE" -eq 0 ]]; then
  if [[ -n "$(git -C "$WT_PATH" status --porcelain)" ]]; then
    if (cd "$WT_PATH" && git add -A && git commit -q -m "handoff: ${TITLE:-${SLUG:-$BRANCH}}"); then
      COMMIT_SHA="$(git -C "$WT_PATH" rev-parse --short HEAD)"
    else
      WARNINGS+=("--commit failed; the work is still uncommitted in $WT_PATH")
    fi
  else
    WARNINGS+=("--commit: the worktree has nothing to commit")
  fi
elif [[ "$COMMIT" -eq 1 ]]; then
  WARNINGS+=("--commit skipped: the run did not pass")
fi

# New columns are appended at the end on purpose: old rows keep their fields and
# simply have no value for them, and handoff-report looks columns up by name.
if [[ ! -f .handoff/usage.csv ]]; then
  printf 'timestamp,branch,model,agy_status,worker_status,duration_s,input_tokens,output_tokens,thinking_tokens,total_tokens,files_changed,acceptance,cache_read_tokens,steps,rounds,provider,model_requested,model_used,cost_usd,category,stop\n' >.handoff/usage.csv
else
  for col in cache_read_tokens steps rounds provider model_requested model_used cost_usd category stop; do
    head -1 .handoff/usage.csv | grep -q "$col" || sed -i "1s/$/,$col/" .handoff/usage.csv
  done
fi
RUN_COST="$(printf '%s' "${COST_USD:-0}" | awk -F. 'NF > 1 { s = $2; sub(/0+$/, "", s); print (s == "" ? $1 : $1 "." s); next } { print }')"
RUN_CATEGORY="${CATEGORY//,/-}"
case "$ACCEPT_RESULT" in
PASS) RUN_STOP="passed" ;;
FAIL*) RUN_STOP="failed_check" ;;
*)
  # A provider refusing on quota is not an unknown error: it is its own stop,
  # and the retry would hit the same wall.
  if [[ "${OUTCOME:-}" == "quota_limit" ]]; then
    RUN_STOP="quota_limit"
  else
    case "$CAP" in
    "turn limit") RUN_STOP="turn_limit" ;;
    timeout | "time limit") RUN_STOP="timeout" ;;
    *) RUN_STOP="error" ;;
    esac
  fi
  ;;
esac
# Every reader splits a row on commas, so no field may hold one (or a line
# break): the branch is refused up front, and a model or status a worker
# printed has them replaced.
csv_safe() { local v="${1//,/-}"; v="${v//$'\n'/ }"; printf '%s' "${v//$'\r'/}"; }
printf '%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s\n' \
  "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(csv_safe "$BRANCH")" "$(csv_safe "${WORKER}:${MODEL:-default}")" \
  "$(csv_safe "${RUN_STATUS:-UNKNOWN}")" "$(csv_safe "${WORKER_STATUS:-}")" \
  "${DURATION:-0}" "${IN_TOKENS:-0}" "${OUT_TOKENS:-0}" "${THINK_TOKENS:-0}" "${TOTAL_TOKENS:-0}" \
  "$((CHANGED_COUNT + UNTRACKED_COUNT))" "$(csv_safe "$ACCEPT_RESULT")" "${CACHE_TOKENS:-0}" "${STEPS:-}" "${ROUNDS_DONE:-1}" \
  "$(csv_safe "${PROVIDER_NAME:-unknown}")" "$(csv_safe "${MODEL_REQUESTED:-default}")" \
  "$(csv_safe "${MODEL_USED:-${MODEL_REQUESTED:-default}}")" \
  "$RUN_COST" "$RUN_CATEGORY" "$RUN_STOP" >>.handoff/usage.csv

# The same row goes to the machine ledger, which is what a monthly allowance is
# summed from. A repo's usage.csv stays the record of that repo's runs.
spend_record "$REPO_ROOT" "$WORKER" "${PROVIDER_NAME:-unknown}" "${MODEL_USED:-${MODEL_REQUESTED:-default}}" \
  "$RUN_COST" "${TOTAL_TOKENS:-0}" "${ACCEPT_RESULT%% *}" \
  "${IN_TOKENS:-0}" "${OUT_TOKENS:-0}" "${CACHE_TOKENS:-0}"
}

# accept_summary: the lines of an acceptance log worth reading. When one of
# them looks like a failure, print the first dozen of those and the log's last
# line; otherwise the last dozen lines. Nothing for a missing or empty log.
accept_summary() {
  local log="$1" hits last
  [[ -s "$log" ]] || return 0
  hits="$(grep -E '^FAIL|[Ee]rror|ERROR|Traceback|panic:|[0-9]+ failed' "$log" | sed -n '1,12p' || true)"
  if [[ -z "$hits" ]]; then
    tail -12 "$log"
    return 0
  fi
  printf '%s\n' "$hits"
  last="$(tail -1 "$log")"
  if ! printf '%s\n' "$hits" | grep -qxF -- "$last"; then
    printf '%s\n' "$last"
  fi
}

# write_report: the report on disk, then prose or JSON, then exit
write_report() {
{
  printf 'handoff: %s %s' "$WORKER" "${RUN_STATUS:-NO_JSON}"
  if [[ -n "$WORKER_STATUS" ]]; then printf '   worker: %s' "$WORKER_STATUS"; fi
  printf '\n'
  printf 'branch: %s   from: %s\n' "$BRANCH" "${BASE_SHA:0:8}"
  printf 'worktree: %s%s\n' "${WT_PATH#"$REPO_ROOT"/}" "$([[ "$REVISION" -eq 1 ]] && printf '   (revision of the same worktree)')"
  printf 'worker: %s %s   duration: %ss' "$WORKER" "${MODEL_REQUESTED:-default}" "${DURATION:-?}"
  if [[ -n "${MODEL_USED:-}" && "${MODEL_USED}" != "${MODEL_REQUESTED:-default}" ]]; then
    printf '   used: %s' "$MODEL_USED"
  fi
  if [[ -n "${PROVIDER_NAME:-}" && "${PROVIDER_NAME}" != "unknown" ]]; then
    printf '   provider: %s' "$PROVIDER_NAME"
  fi
  if [[ -n "$STEPS" ]]; then printf '   steps: %s' "$STEPS"; fi
  if [[ -n "$COST_USD" ]]; then
    if [[ "$WORKER" == "vibe" && "$COST_USD" =~ ^0([.]0+)?$ ]]; then
      printf '   cost: $%.2f (vibe prices this model at 0)' "$COST_USD"
    else
      printf '   cost: $%.2f' "$COST_USD"
    fi
  fi
  printf '\n'
  printf 'tokens: in %s  cache %s  out %s  think %s  total %s\n' "${IN_TOKENS:-?}" "${CACHE_TOKENS:-?}" "${OUT_TOKENS:-?}" "${THINK_TOKENS:-?}" "${TOTAL_TOKENS:-?}"
  printf 'files:  %s changed' "$CHANGED_COUNT"
  if [[ -n "$STAT_LINE" ]]; then
    printf '   (%s)' "$(printf '%s' "$STAT_LINE" | sed -E 's/^ +//')"
  fi
  printf '\n'
  printf 'accept: %s — %s\n' "$ACCEPT_RESULT" "$ACCEPT"
  if [[ "$ROUNDS_DONE" -gt 1 ]]; then
    printf 'rounds: %s\n' "$ROUNDS_DONE"
  fi
  for note in "${RESUME_NOTES[@]}"; do
    printf 'resume: %s\n' "$note"
  done

  if [[ "$CHANGED_COUNT" -gt 0 ]]; then
    printf 'changed:\n'
    # Each file with its line counts, files outside Scope first, then by size.
    CHANGED_LINES="$(printf '%s' "$FILES_JSON" | jq -r '
      sort_by([(if .in_scope then 1 else 0 end), -(.added + .deleted)])
      | .[]
      | "\(.path)  +\(.added) -\(.deleted)"
        + (if .in_scope then "" else "   outside Scope" end)')"
    if [[ -n "$CHANGED_LINES" ]]; then
      printf '%s\n' "$CHANGED_LINES" | sed -n '1,25p' | sed 's/^/  /'
    else
      printf '%s\n' "$CHANGED" | sed -n '1,25p' | sed 's/^/  /'
    fi
    if [[ "$CHANGED_COUNT" -gt 25 ]]; then printf '  … %s more\n' "$((CHANGED_COUNT - 25))"; fi
  fi
  if [[ "$UNTRACKED_COUNT" -gt 0 ]]; then
    printf 'new files:\n'
    printf '%s\n' "$UNTRACKED" | sed -n '1,25p' | sed 's/^/  /'
    if [[ "$UNTRACKED_COUNT" -gt 25 ]]; then printf '  … %s more\n' "$((UNTRACKED_COUNT - 25))"; fi
  fi

  if [[ -n "$SUMMARY" ]]; then
    printf 'worker summary:\n'
    printf '%s\n' "$SUMMARY" | fold -s -w 100 | sed -n '1,20p' | sed 's/^/  /'
  fi
  if [[ -n "$TESTS_RUN" ]]; then
    printf 'worker tests: %s\n' "$(printf '%s' "$TESTS_RUN" | tr '\n' ' ' | cut -c1-300)"
  fi
  if [[ -n "$UNCERTAINTIES" ]]; then
    printf 'uncertainties:\n'
    while IFS= read -r line; do
      if [[ -n "$line" ]]; then printf '  - %s\n' "$line"; fi
    done <<<"$UNCERTAINTIES"
  fi
  if [[ "$FINDINGS_JSON" != '[]' ]]; then
    printf 'findings:\n'
    jq -r '.[] | "  [\(.severity)] \(.file):\(.line)  \(.claim)"' <<<"$FINDINGS_JSON"
  fi
  if [[ ${#WARNINGS[@]} -gt 0 ]]; then
    printf 'warnings:\n'
    for w in "${WARNINGS[@]}"; do printf '  - %s\n' "$w"; done
  fi
  if [[ "$ACCEPT_EXIT" -ne 0 ]]; then
    printf 'acceptance output (tail):\n'
    if [[ -s "$RUN_DIR/last-accept.log" ]]; then
      accept_summary "$RUN_DIR/last-accept.log" | sed 's/^/  /'
    else
      printf '  (no output)\n'
    fi
  fi

  printf 'full output: %s/last-run.json' "$REL_RUN"
  [[ "$WORKER" == "vibe" ]] && printf '   export: %s/vibe-out/export.json' "$REL_RUN"
  printf '\n'
  if [[ -n "$COMMIT_SHA" ]]; then
    printf 'commit: %s on %s   (merge with: git merge %s)\n' "$COMMIT_SHA" "$BRANCH" "$BRANCH"
  elif [[ "$VERDICT" == "OK" ]]; then
    printf 'next: git -C %s diff   then commit there, or re-run with --commit\n' "${WT_PATH#"$REPO_ROOT"/}"
  fi
  if [[ -n "$CONV_ID" ]]; then printf 'conversation: %s\n' "$CONV_ID"; fi
  if [[ "$VERDICT" == "OK" ]]; then
    printf 'HANDOFF: OK\n'
  else
    printf 'HANDOFF: FAILED %s %s\n' "$EXIT_CODE" "$VERDICT_REASON"
  fi
  true
} >"$RUN_DIR/last-report.md"

if [[ "$JSON_MODE" -eq 1 ]]; then
  # Numeric fields may be empty on a failed run; normalise before handing them
  # to jq, which is stricter than the prose report.
  num() { [[ "$1" =~ ^[0-9]+$ ]] && printf '%s' "$1" || printf '0'; }
  J_IN="$(num "${IN_TOKENS:-0}")"
  J_CACHE="$(num "${CACHE_TOKENS:-0}")"
  J_OUT="$(num "${OUT_TOKENS:-0}")"
  J_THINK="$(num "${THINK_TOKENS:-0}")"
  J_TOTAL="$(num "${TOTAL_TOKENS:-0}")"
  # add_num sums rounds as "7.000000": a decimal, which num() would zero.
  J_DURATION="${DURATION:-0}"
  [[ "$J_DURATION" =~ ^[0-9]+([.][0-9]+)?$ ]] || J_DURATION=0
  J_STEPS="$(num "${STEPS:-0}")"
  J_COST="${COST_USD:-0}"
  [[ "$J_COST" =~ ^[0-9]+([.][0-9]+)?$ ]] || J_COST=0
  CHANGED_JSON="$(json_lines ${CHANGED_PATHS:+"$CHANGED_PATHS"})"
  WARNINGS_JSON="$(json_lines "${WARNINGS[@]}")"
  ACCEPT_SUMMARY=()
  if [[ "$ACCEPT_EXIT" -ne 0 ]]; then
    while IFS= read -r line; do ACCEPT_SUMMARY+=("$line"); done \
      < <(accept_summary "$RUN_DIR/last-accept.log")
  fi
  ACCEPT_SUMMARY_JSON="$(json_lines ${ACCEPT_SUMMARY[@]+"${ACCEPT_SUMMARY[@]}"})"
  jq -n \
    --arg verdict "$VERDICT" --argjson exit_code "$EXIT_CODE" --arg reason "$VERDICT_REASON" \
    --arg branch "$BRANCH" --arg worker "$WORKER" --arg model "${MODEL:-default}" \
    --arg worktree "${WT_PATH#"$REPO_ROOT"/}" --arg commit_sha "$COMMIT_SHA" \
    --arg provider "${PROVIDER_NAME:-unknown}" --arg model_requested "${MODEL_REQUESTED:-default}" \
    --arg model_used "${MODEL_USED:-${MODEL_REQUESTED:-default}}" \
    --arg worker_status "$WORKER_STATUS" --arg run_status "${RUN_STATUS:-}" \
    --arg acceptance "$ACCEPT_RESULT" --argjson acceptance_exit "$ACCEPT_EXIT" \
    --arg acceptance_cmd "$ACCEPT" \
    --argjson files_changed "$CHANGED_COUNT" --argjson changed "$CHANGED_JSON" \
    --argjson diffstat "$DIFFSTAT_JSON" \
    --argjson files "$FILES_JSON" \
    --argjson acceptance_summary "$ACCEPT_SUMMARY_JSON" \
    --argjson input_tokens "$J_IN" --argjson cache_read_tokens "$J_CACHE" \
    --argjson output_tokens "$J_OUT" --argjson thinking_tokens "$J_THINK" \
    --argjson total_tokens "$J_TOTAL" --argjson duration_s "$J_DURATION" \
    --argjson steps "$J_STEPS" --argjson cost_usd "$J_COST" \
    --argjson warnings "$WARNINGS_JSON" --arg summary "$SUMMARY" \
    --argjson findings "$FINDINGS_JSON" \
    --arg conversation "$CONV_ID" --arg report "$REL_RUN/last-report.md" \
    --argjson rounds "$ROUNDS_DONE" \
    '{verdict: $verdict, exit_code: $exit_code, reason: $reason,
      branch: $branch, worker: $worker, model: $model,
      worktree: $worktree, commit: $commit_sha,
      provider: $provider, model_requested: $model_requested, model_used: $model_used,
      worker_status: $worker_status, run_status: $run_status,
      acceptance: {result: $acceptance, exit_code: $acceptance_exit, command: $acceptance_cmd,
                   summary: $acceptance_summary},
      files_changed: $files_changed, changed: $changed,
      diffstat: $diffstat,
      files: $files,
      tokens: {input: $input_tokens, cache_read: $cache_read_tokens,
               output: $output_tokens, thinking: $thinking_tokens, total: $total_tokens},
      duration_s: $duration_s, steps: $steps, cost_usd: $cost_usd, rounds: $rounds,
      warnings: $warnings, summary: $summary, findings: $findings,
      conversation: $conversation,
      report: $report}'
else
  cat "$RUN_DIR/last-report.md"
fi

VERDICT_DONE=1
exit "$EXIT_CODE"
}

run_flow() {
  resolve_worker
  load_adapter
  resolve_settings
  validate_flags
  guard_repo
  preflight
  prepare_branch
  dry_run_plan
  # From here the run has a RUN_DIR to write its stage into, and a reader
  # elsewhere on the machine can see it is in progress and where it got to;
  # on_exit removes the file however the run ends. It is marked before the
  # worktree exists, so prune never sees a run's worktree without its marker.
  mark_stage setup
  prepare_worktree
  load_prompt
  run_rounds # marks "worker" with its round
  mark_stage accept
  assess_run
  mark_stage commit
  record_commit
  mark_stage report
  write_report
}
