#!/usr/bin/env bash
# recommend.sh — what the runs measured, per category, and how to route it
#
#   handoff recommend [--category X] [--json]
#
# Reads `handoff-report --global --json` and prints one row per category: the
# model that measured best, why, and whether that value is already the routed
# one. It never writes a config file and never calls `handoff config`: a pick is
# a suggestion, and the printed command is the only thing that would route it.
#
# A category where only one model has 3+ runs has nothing to compare, so the
# report lists it under `single` instead of `picks`: recommend names the lone
# model and offers no command, because there is no pick to route yet.
#
# HANDOFF_RECOMMEND_FROM names a report JSON to read instead of running the
# report, which is the seam the tests use.

# The routed value for a category, from the merged config this run already read.
_recommend_routed() { # <category> -> value, or empty when nothing is routed
  local file="${CONFIG_READ:-}" repo
  if [[ -z "$file" || ! -f "$file" ]]; then
    repo="$(git rev-parse --show-toplevel 2>/dev/null || true)"
    if [[ -n "$repo" && -f "$repo/.handoff.json" ]]; then
      file="$(cfg_merged "$repo/.handoff.json")"
    else
      file="$USER_CONFIG"
    fi
  fi
  [[ -n "$file" && -f "$file" ]] || return 0
  jq -r --arg c "$1" '.routing[$c] // empty' "$file" 2>/dev/null
}

cmd_recommend() {
  local only="" json=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --category)
      if [[ $# -lt 2 ]]; then
        printf 'error: --category needs a name\n' >&2
        return 3
      fi
      only="$2"
      shift 2
      ;;
    --category=*)
      only="${1#*=}"
      shift
      ;;
    --json)
      json=1
      shift
      ;;
    help | --help | -h)
      usage
      return 0
      ;;
    *)
      printf 'error: unknown option: %s\n' "$1" >&2
      return 3
      ;;
    esac
  done

  if ! command -v jq >/dev/null 2>&1; then
    printf 'error: no run data\n' >&2
    return 3
  fi

  local doc=""
  if [[ -n "${HANDOFF_RECOMMEND_FROM:-}" ]]; then
    [[ -f "$HANDOFF_RECOMMEND_FROM" ]] &&
      doc="$(cat "$HANDOFF_RECOMMEND_FROM" 2>/dev/null)"
  else
    doc="$("$BIN_DIR/handoff-report" --global --json 2>/dev/null)" || doc=""
  fi
  if [[ -z "$doc" ]] || ! jq -e . >/dev/null 2>&1 <<<"$doc"; then
    printf 'error: no run data\n' >&2
    return 3
  fi

  local sel='.'
  [[ -n "$only" ]] && sel='map(select(.category == $cat))'
  local rows singles
  rows="$(jq -r --arg cat "$only" \
    "(.picks // []) | $sel | sort_by(.category)
     | .[] | [.category, .model, .reason, (.runs // 0), (.pass_rate // 0)]
     | @tsv" <<<"$doc" 2>/dev/null)" || rows=""
  # An older report has no `single` key at all: it means nothing was measured
  # on its own either.
  singles="$(jq -r --arg cat "$only" \
    "(.single // []) | $sel | sort_by(.category)
     | .[] | [.category, .model, (.runs // 0), (.pass_rate // 0)]
     | @tsv" <<<"$doc" 2>/dev/null)" || singles=""

  if [[ -z "$rows" && -z "$singles" ]]; then
    if [[ "$json" -eq 1 ]]; then
      printf '{"recommendations":[]}\n'
    elif [[ -n "$only" ]]; then
      printf 'no pick for %s\n' "$only"
    else
      printf 'no category has enough runs yet\n'
    fi
    return 0
  fi

  local -a out=() lone=()
  local cat pick reason runs pass routed cmd model
  while IFS=$'\t' read -r cat pick reason runs pass; do
    [[ -n "$cat" ]] || continue
    routed="$(_recommend_routed "$cat")"
    cmd=""
    [[ "$routed" != "$pick" ]] &&
      cmd="handoff config --user set routing.$cat $pick"
    if [[ "$json" -eq 1 ]]; then
      out+=("$(jq -cn \
        --arg c "$cat" --arg p "$pick" --arg r "$reason" \
        --arg runs "$runs" --arg pass "$pass" \
        --arg rt "$routed" --arg cmd "$cmd" \
        '{category: $c, pick: $p, reason: $r,
          runs: (($runs | tonumber?) // 0),
          pass_rate: (($pass | tonumber?) // 0),
          routed: (if $rt == "" then null else $rt end),
          command: (if $cmd == "" then null else $cmd end)}')")
    else
      printf '%s  %s  %s  routed: %s\n' "$cat" "$pick" "$reason" "${routed:--}"
      [[ -n "$cmd" ]] && printf '  to use it: %s\n' "$cmd"
    fi
  done <<<"$rows"

  while IFS=$'\t' read -r cat model runs pass; do
    [[ -n "$cat" ]] || continue
    if [[ "$json" -eq 1 ]]; then
      lone+=("$(jq -cn \
        --arg c "$cat" --arg m "$model" --arg runs "$runs" --arg pass "$pass" \
        '{category: $c, model: $m,
          runs: (($runs | tonumber?) // 0),
          pass_rate: (($pass | tonumber?) // 0)}')")
    else
      printf '%s  only %s measured (%s runs), no comparison yet\n' \
        "$cat" "$model" "$runs"
    fi
  done <<<"$singles"

  if [[ "$json" -eq 1 ]]; then
    local recs="[]" alone="[]"
    [[ ${#out[@]} -gt 0 ]] &&
      recs="$(printf '%s\n' "${out[@]}" | jq -s '.')"
    [[ ${#lone[@]} -gt 0 ]] &&
      alone="$(printf '%s\n' "${lone[@]}" | jq -s '.')"
    jq -cn --argjson r "$recs" --argjson s "$alone" \
      '{recommendations: $r, single: $s}'
  else
    printf 'A pick is a suggestion; nothing is routed until you run the command.\n'
  fi
  return 0
}
