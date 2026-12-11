#!/usr/bin/env bash
# models.sh — `handoff models`: what a worker CLI offers, or how to name a model
#
# Sourced by bin/handoff; defines functions only, runs nothing.
#
# Only some CLIs can be asked. `agy models` and `opencode models` print a list;
# `claude models` is a prompt that spends a request, `codex models` wants a
# terminal, and copilot has no such subcommand at all. So discovery lives in the
# adapter (`adapter_models`), where the author verified it per CLI, and never in
# a generic "try $cli models" probe here — that mistake costs money.
#
# A provider that cannot be asked is an answer, not a failure: it prints the
# instructions a person needs instead. Same reasoning as quota's "no published
# source says so rather than showing a number".

MODELS_TTL_DEFAULT=86400  # a catalogue moves in weeks, not minutes
MODELS_TIMEOUT_DEFAULT=30 # one request, but a cold CLI may have to log in and fetch
MODELS_FAILURE_TTL=300    # a failure is remembered for five minutes, not a day

# Run one adapter's hook out of process, under timeout, with the worker's own
# command name available to it. Exit code 4 means the adapter has no such hook:
# a stated gap, not a failure (the same convention as quota_hook).
models_hook() { # <adapter file> <command> <seconds> [hook name]
  WORKER_CMD="$2" timeout "$3" bash -c '
    source "$1" >/dev/null 2>&1 || exit 3
    declare -F "$2" >/dev/null 2>&1 || exit 4
    "$2"' handoff-models "$1" "${4:-adapter_models}"
}

# models_entry: one worker as JSON. Reads the cache unless refreshing, and only
# caches what was actually listed (the instructions are static text and cost
# nothing to repeat).
models_entry() { # <name> <adapter file> <command> <configured model> <refresh 0|1>
  local name="$1" file="$2" cmd="$3" model="$4" refresh="$5"
  local provider entry="" rc=0 out="" err="" epoch at known=""

  provider="$(
    source "$file" >/dev/null 2>&1
    printf '%s' "${adapter_provider:-}"
  )"
  epoch="$(date -u +%s)"
  at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

  if [[ "$refresh" -eq 0 && -f "$MODELS_CACHE" ]]; then
    # A list is good for a day; a failure is good for a few minutes, so a wizard
    # re-run does not sit through the same timeout again, and a CLI that came
    # back online is not ignored for a day.
    entry="$(jq -c --arg w "$name" --argjson now "$epoch" --argjson ttl "$MODELS_TTL" \
      --argjson ftl "$MODELS_FAILURE_TTL" '
      .workers[$w] // empty
      | select(.source == "listed" or .source == "unavailable")
      | select((.observed_epoch // 0)
               + (if .source == "listed" then $ttl else $ftl end) > $now)' \
      "$MODELS_CACHE" 2>/dev/null || true)"
    if [[ -n "$entry" ]]; then
      entry="$(printf '%s' "$entry" | jq -c --arg c "$cmd" --arg m "$model" '
        . + {cached: true, command: $c,
             model: (if $m == "" then null else $m end)}')"
      printf '%s' "$entry"
      return 0
    fi
  fi

  err="$(mktemp 2>/dev/null || true)"
  if out="$(models_hook "$file" "$cmd" "$MODELS_TIMEOUT" 2>"${err:-/dev/null}")"; then
    rc=0
  else
    rc=$?
  fi
  local why=""
  why="$(grep -m1 -v '^[[:space:]]*$' "${err:-/dev/null}" 2>/dev/null | cut -c1-200 || true)"
  [[ -n "${err:-}" ]] && rm -f "$err"

  case "$rc" in
  0)
    # id, or id<TAB>label. A row with no id shape is not a model, so it is
    # dropped rather than shown as one.
    entry="$(printf '%s' "$out" | jq -Rn --arg n "$name" --arg p "$provider" \
      --arg c "$cmd" --arg m "$model" --arg at "$at" --argjson e "$epoch" '
      [inputs | split("\t")
       | {id: (.[0] // ""), label: (.[1] // "")}
       | select(.id | test("^[A-Za-z0-9][A-Za-z0-9._:/-]*$"))] as $models
      | {name: $n, provider: (if $p == "" then null else $p end), command: $c,
         model: (if $m == "" then null else $m end),
         installed: true,
         source: (if ($models | length) > 0 then "listed" else "unknown" end),
         models: $models, instructions: null, reason: null,
         observed_at: $at, observed_epoch: $e}')"
    ;;
  1)
    # The CLI cannot be asked, but its adapter may still print the ids its author
    # knows it takes. That is a built-in list, not a reading: when there is one,
    # the entry says "known" and the prose says it may be out of date.
    known="$(models_hook "$file" "$cmd" "$MODELS_TIMEOUT" adapter_known_models 2>/dev/null || true)"
    entry="$(printf '%s' "$known" | jq -Rn --arg n "$name" --arg p "$provider" \
      --arg c "$cmd" --arg m "$model" --arg i "$out" --arg r "$why" '
      [inputs | split("\t")
       | {id: (.[0] // ""), label: (.[1] // "")}
       | select(.id | test("^[A-Za-z0-9][A-Za-z0-9._:/-]*$"))] as $models
      | {name: $n, provider: (if $p == "" then null else $p end), command: $c,
         model: (if $m == "" then null else $m end), installed: true,
         source: (if ($models | length) > 0 then "known" else "instructions" end),
         models: $models, instructions: $i,
         reason: (if $r == "" then null else $r end), observed_at: null,
         observed_epoch: 0}')"
    ;;
  4)
    entry="$(jq -nc --arg n "$name" --arg p "$provider" --arg c "$cmd" --arg m "$model" '
      {name: $n, provider: (if $p == "" then null else $p end), command: $c,
       model: (if $m == "" then null else $m end), installed: true,
       source: "unknown", models: [],
       instructions: "the \($n) adapter does not say how to choose a model yet; see share/workers/README.md",
       reason: null, observed_at: null, observed_epoch: 0}')"
    ;;
  *)
    # A listing that failed is neither a list nor instructions: keep the reason
    # and any instructions the adapter printed, and say it could not be asked.
    entry="$(jq -nc --arg n "$name" --arg p "$provider" --arg c "$cmd" --arg m "$model" \
      --arg i "$out" --arg r "${why:-the listing command failed (exit $rc)}" \
      --arg at "$at" --argjson e "$epoch" '
      {name: $n, provider: (if $p == "" then null else $p end), command: $c,
       model: (if $m == "" then null else $m end), installed: true,
       source: "unavailable",
       models: [], instructions: (if $i == "" then null else $i end), reason: $r,
       observed_at: $at, observed_epoch: $e}')"
    ;;
  esac

  # Remember a listing so a repaint, or the next question, costs nothing - and
  # remember a failure briefly, so the same timeout is not paid twice in a row.
  if [[ "$(jq -r '.source' <<<"$entry" 2>/dev/null || true)" =~ ^(listed|unavailable)$ ]] &&
    mkdir -p "$(dirname "$MODELS_CACHE")" 2>/dev/null; then
    local base='{"version":1,"workers":{}}'
    [[ -f "$MODELS_CACHE" ]] && base="$(cat "$MODELS_CACHE" 2>/dev/null || printf '%s' "$base")"
    [[ -n "$base" ]] || base='{"version":1,"workers":{}}'
    if printf '%s' "$entry" | jq -c --argjson base "$base" '
      . as $e | $base | .version = 1
      | .workers = ((.workers // {}) + {($e.name): ($e | del(.cached))})' \
      >"$MODELS_CACHE.tmp" 2>/dev/null; then
      mv "$MODELS_CACHE.tmp" "$MODELS_CACHE" 2>/dev/null || rm -f "$MODELS_CACHE.tmp"
    else
      rm -f "$MODELS_CACHE.tmp"
    fi
  fi

  printf '%s' "$entry"
}

# cmd_models: the list, or the way to get one, for the workers on this machine.
# It never probes a CLI that is not installed, and never asks for a login.
cmd_models() {
  local json=0 refresh=0 only=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --json)
      json=1
      shift
      ;;
    --refresh)
      refresh=1
      shift
      ;;
    --worker)
      only="${2:?--worker needs a name}"
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "error: models takes --worker, --json, --refresh and --help (got: $1)" >&2
      exit 3
      ;;
    esac
  done

  if [[ -n "$only" && ! -f "$SHARE_DIR/workers/$only.sh" ]]; then
    echo "error: no adapter for $only" >&2
    echo "       available: $(cd "$SHARE_DIR/workers" 2>/dev/null && ls *.sh 2>/dev/null | sed 's/[.]sh$//' | paste -sd' ')" >&2
    exit 3
  fi

  # One cache for the machine: a catalogue is the provider's, not this repo's.
  MODELS_CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/handoff/models.json"
  MODELS_TTL="${HANDOFF_MODELS_TTL:-$MODELS_TTL_DEFAULT}"
  [[ "$MODELS_TTL" =~ ^[0-9]+$ ]] || MODELS_TTL="$MODELS_TTL_DEFAULT"
  MODELS_TIMEOUT="${HANDOFF_MODELS_TIMEOUT:-$MODELS_TIMEOUT_DEFAULT}"
  [[ "$MODELS_TIMEOUT" =~ ^[0-9]+$ ]] || MODELS_TIMEOUT="$MODELS_TIMEOUT_DEFAULT"

  # What the config says about each worker, if this is a repo or a machine file
  # exists at all. Discovery must work with no config, so every read is optional.
  local cfg='{}' repo=""
  repo="$(git rev-parse --show-toplevel 2>/dev/null || true)"
  if [[ -n "$repo" && -f "$repo/.handoff.json" ]]; then
    cfg="$(effective_config "$repo/.handoff.json" 2>/dev/null || printf '{}')"
  elif [[ -f "$USER_CONFIG" ]]; then
    cfg="$(cat "$USER_CONFIG" 2>/dev/null || printf '{}')"
  fi
  jq -e . >/dev/null 2>&1 <<<"$cfg" || cfg='{}'

  local -a entries=()
  local f name cmd model installed
  for f in "$SHARE_DIR"/workers/*.sh; do
    [[ -f "$f" ]] || continue
    name="$(basename "$f" .sh)"
    [[ -n "$only" && "$name" != "$only" ]] && continue
    cmd="$(jq -r --arg w "$name" '.workers[$w].command // empty' <<<"$cfg" 2>/dev/null || true)"
    [[ -n "$cmd" ]] || cmd="$name"
    model="$(jq -r --arg w "$name" \
      '.workers[$w].default // .workers[$w].model // empty' <<<"$cfg" 2>/dev/null || true)"
    installed=true
    command -v "$cmd" >/dev/null 2>&1 || installed=false
    if [[ "$installed" == false ]]; then
      # Nothing to ask: say which command is missing instead of failing on it.
      entries+=("$(jq -nc --arg n "$name" --arg c "$cmd" --arg m "$model" '
        {name: $n, provider: null, command: $c, installed: false,
         model: (if $m == "" then null else $m end), source: "unavailable",
         models: [], instructions: null,
         reason: ("\($c) is not on PATH"), observed_at: null, observed_epoch: 0}')")
      continue
    fi
    entries+=("$(models_entry "$name" "$f" "$cmd" "$model" "$refresh")")
  done

  # The presets and the free-plan rule: a shipped file a user may override with
  # `models.presets` in the config. Both are optional, so discovery works with
  # neither; the free flag is computed here, on the way out, never in the cache,
  # so an entry cached before the rule existed still comes back marked.
  local presets_file="$SHARE_DIR/model-presets.json"
  local free_rule='{}' presets_json='[]' pinned_from="shipped" free_only=false cfg_presets
  if [[ -f "$presets_file" ]]; then
    free_rule="$(jq -c '.free // {}' "$presets_file" 2>/dev/null || printf '{}')"
  fi
  cfg_presets="$(jq -c '.models.presets // empty' <<<"$cfg" 2>/dev/null || true)"
  if [[ -n "$cfg_presets" ]]; then
    # The config's own list wins. `config set models.presets` stores objects,
    # but a hand-edited "worker:model" string is read the same way.
    pinned_from="config"
    presets_json="$(jq -c 'map(if type == "string"
      then (if contains(":")
            then {label: ., worker: .[0:index(":")], model: .[(index(":") + 1):]}
            else {label: ., worker: ., model: ""} end)
      else {label: (.label // ""), worker: (.worker // ""), model: (.model // "")}
      end)' <<<"$cfg_presets" 2>/dev/null || printf '[]')"
  elif [[ -f "$presets_file" ]]; then
    presets_json="$(jq -c '.pinned // []' "$presets_file" 2>/dev/null || printf '[]')"
  fi
  if jq -e '.models.free_only == true' <<<"$cfg" >/dev/null 2>&1; then
    free_only=true
  fi

  local doc
  doc="$(jq -nc --argjson ttl "$MODELS_TTL" --arg cache "$MODELS_CACHE" \
    --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --argjson fr "$free_rule" --argjson p "$presets_json" \
    --argjson fo "$free_only" --arg pf "$pinned_from" \
    --argjson w "$(if [[ ${#entries[@]} -gt 0 ]]; then printf '%s\n' "${entries[@]}" | jq -s .; else printf '[]'; fi)" '
    # A glob rule per worker, `*` the only metacharacter (read as ".*"):
    # everything else in the pattern is a literal character.
    def glob2re:
      split("") | map(if . == "*" then ".*"
                      elif test("[\\^$.|?+{}\\[\\]]") then "\\" + .
                      else . end) | join("");
    # An unknown plan is not free: no rule for the worker means false.
    def isfree($id; $globs):
      (($globs | type) == "array") and (($globs | length) > 0)
      and any($globs[]; . as $g | $id | test("^" + ($g | glob2re) + "$"));
    {generated_at: $at, ttl: $ttl, cache: $cache,
     free_only: $fo, free_rule: $fr, presets: $p, pinned_from: $pf,
     workers: ($w | map(. + {cached: (.cached // false)})
       | map((.name as $n | $fr[$n]) as $g
             | .models |= map(. + {free: isfree(.id; $g)})))}')"

  if [[ "$json" -eq 1 ]]; then
    printf '%s\n' "$doc"
    return 0
  fi

  # The prose: what was read, or what to do instead. A provider that cannot be
  # asked is printed the same size as one that can — it is an answer.
  printf 'models\n'
  printf '%s\n' "$(jq -r '
    .workers[]
    | (if .installed == false then "  - \(.name) (\(.command) is not on PATH)" else
       if .source == "listed" then
         "  = \(.name)\(if .provider then "  \(.provider)" else "" end)   "
         + ((.models | length) | tostring) + " model(s)"
         + (if .cached then "   (cached)" else "" end)
         + (if .model then "   default: \(.model)" else "" end)
         + "\n" + ([.models[] | "      " + .id + (if .label == "" then "" else "   " + .label end)
                    + (if .free then "   (free)" else "" end)] | join("\n"))
       elif .source == "known" then
         "  ~ \(.name)\(if .provider then "  \(.provider)" else "" end)   "
         + ((.models | length) | tostring) + " known model(s), may be out of date"
         + (if .model then "   default: \(.model)" else "" end)
         + "\n" + ([.models[] | "      " + .id
                    + (if .label == "" then "" else "   " + .label end)
                    + (if .free then "   (free)" else "" end)] | join("\n"))
         + (if (.instructions // "") == "" then ""
            else "\n" + (.instructions | split("\n") | map("      " + .) | join("\n")) end)
       elif .source == "instructions" then
         "  - \(.name)\(if .provider then "  \(.provider)" else "" end)   cannot be listed"
         + (if .model then "   default: \(.model)" else "" end)
         + "\n" + ((.instructions // "") | split("\n") | map("      " + .) | join("\n"))
       elif .source == "unavailable" then
         "  - \(.name)   not asked: \(.reason)"
         + (if .instructions then "\n" + (.instructions | split("\n") | map("      " + .) | join("\n")) else "" end)
       else
         "  - \(.name)   cannot be listed\n      " + (.instructions // "")
       end end)' <<<"$doc")"
  printf '  presets\n'
  printf '%s\n' "$(jq -r '.presets[]
    | "      " + .label + "   " + .worker + ":"
      + (if .model == "" then "default" else .model end)' <<<"$doc")"
  if [[ "$(jq -r '.free_only' <<<"$doc")" == "true" ]]; then
    printf '  free only: on\n'
  fi
  printf '\n  a worker keeps its own login; nothing here asks for one\n'
}
