#!/usr/bin/env bash
# credits.sh — the usage ledger, and credits folded into the quota object
#
# Sourced by bin/handoff; defines functions only, runs nothing.
spend_record() { # <repo> <worker> <provider> <model> <cost> <tokens> <acceptance> [in] [out] [cache_read]
  local dir header old
  header='timestamp,repo,worker,provider,model,cost_usd,total_tokens,acceptance,input_tokens,output_tokens,cache_read_tokens'
  old='timestamp,repo,worker,provider,model,cost_usd,total_tokens,acceptance'
  dir="$(dirname "$SPEND_LEDGER")"
  mkdir -p "$dir" 2>/dev/null || return 0
  if [[ ! -f "$SPEND_LEDGER" ]]; then
    printf '%s\n' "$header" >>"$SPEND_LEDGER" 2>/dev/null || return 0
  elif [[ "$(head -1 "$SPEND_LEDGER" 2>/dev/null)" == "$old" ]]; then
    # Rows are read by column position, so the old rows stay as they are and read
    # as zero for the three columns added at the end.
    sed -i "1s/.*/$header/" "$SPEND_LEDGER" 2>/dev/null || true
  fi
  printf '%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${1//,/ }" "${2//,/ }" "${3//,/ }" "${4//,/ }" \
    "${5:-0}" "${6:-0}" "${7//,/ }" "${8:-0}" "${9:-0}" "${10:-0}" \
    >>"$SPEND_LEDGER" 2>/dev/null || true
}

# The cycle a monthly allowance runs on: reset_day (1 to 28, default 1) is the
# first day of the period. Prints "<cycle start ISO> <next reset ISO>".
quota_with_credits() { # <entries JSON>
  local entries="$1" out="$1"
  [[ -f "$USER_CONFIG" ]] || {
    printf '%s' "$entries"
    return 0
  }
  local keys key monthly used used_at reset_day note start next spent window
  keys="$(jq -r '.credits // {} | keys[]' "$USER_CONFIG" 2>/dev/null || true)"
  [[ -n "$keys" ]] || {
    printf '%s' "$entries"
    return 0
  }
  # A worker name is more specific than a provider name, so it wins when both are
  # configured: the first monthly window added is the one that stays.
  local names ordered name
  names="$(printf '%s' "$entries" | jq -r '.[].name' 2>/dev/null || true)"
  ordered=""
  for name in $names; do
    grep -qxF -- "$name" <<<"$keys" && ordered+="$name"$'\n'
  done
  while IFS= read -r name; do
    [[ -n "$name" ]] && ! grep -qxF -- "$name" <<<"$ordered" && ordered+="$name"$'\n'
  done <<<"$keys"
  while IFS= read -r key; do
    [[ -n "$key" ]] || continue
    monthly="$(jq -r --arg k "$key" '.credits[$k].monthly_usd // empty' "$USER_CONFIG" 2>/dev/null || true)"
    used="$(jq -r --arg k "$key" '.credits[$k].used_usd // empty' "$USER_CONFIG" 2>/dev/null || true)"
    used_at="$(jq -r --arg k "$key" '.credits[$k].used_at // empty' "$USER_CONFIG" 2>/dev/null || true)"
    reset_day="$(jq -r --arg k "$key" '.credits[$k].reset_day // 1' "$USER_CONFIG" 2>/dev/null || true)"
    note="$(jq -r --arg k "$key" '.credits[$k].note // empty' "$USER_CONFIG" 2>/dev/null || true)"
    read -r start next <<<"$(quota_cycle "$reset_day")" || true
    spent="$(quota_spent "$key" "$start")"
    local at_epoch=""
    [[ -n "$used_at" ]] && at_epoch="$(date -u -d "$used_at" +%s 2>/dev/null || true)"
    window="$(jq -nc --argjson monthly "${monthly:-0}" --arg used "${used:-}" \
      --arg used_at "$used_at" --argjson spent "${spent:-0}" \
      --arg resets "$next" --arg note "$note" --argjson at "${at_epoch:-0}" '
      ($monthly > 0) as $has_limit
      | ($used != "") as $manual
      | (if $manual then (($used | tonumber?) // 0) else $spent end) as $u
      | {kind: "monthly",
         label: (if $has_limit then "monthly" else "spend" end),
         window_s: 2592000,
         used_percentage: (if $has_limit
                           then ([($u / $monthly * 100), 0] | max
                                 | if . > 100 then 100 else . end
                                 | (. * 100 | round) / 100)
                           else null end),
         resets_at: (if $has_limit and $resets != "" then $resets else null end),
         limit: (if $has_limit then $monthly else null end),
         used: (($u * 100 | round) / 100),
         # The same derived field QUOTA_NORMALIZE fills for adapter windows: this
         # one is appended after that pass, so it fills its own.
         remaining_percentage: (if $has_limit
                                then (100 - (([($u / $monthly * 100), 0] | max
                                             | if . > 100 then 100 else . end
                                             | (. * 100 | round) / 100)))
                                else null end),
         entered_at: $at,
         remaining: (if $has_limit then ((($monthly - $u) * 100 | round) / 100) else null end),
         unit: "usd",
         manual: $manual,
         note: (if $manual
                then ("you entered this" +
                      (if $used_at != "" then " on " + ($used_at | .[0:10]) else "" end) +
                      "; the provider meter may be higher")
                elif $has_limit
                then "handoff runs only; the provider meter may be higher"
                else ($note | if . == "" then "no monthly limit configured" else . end)
                end)}')"
    [[ -n "$window" ]] || continue
    out="$(jq -c --arg k "$key" --argjson w "$window" --argjson now "$QuotaNow" '
      map(if (.name == $k or (.provider // "") == $k
               or ((.model // "") | startswith($k + ":")))
            and ([.windows[] | select(.kind == "monthly")] | length) == 0
          then .windows += [$w]
               | .available = true
               | .source = (.source // ("credits." + $k))
               # A figure you entered is as old as the day you entered it; a sum
               # from the ledger is current by construction.
               | .observed_epoch = (if $w.manual and $w.entered_at > 0 then $w.entered_at else $now end)
          else . end)' <<<"$out")"
  done <<<"$ordered"
  printf '%s' "$out"
}
