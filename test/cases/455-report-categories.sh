# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

repo="$(new_repo)"
mkdir -p "$repo/.handoff"
cat >"$repo/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,agy_status,worker_status,duration_s,input_tokens,output_tokens,thinking_tokens,total_tokens,files_changed,acceptance,cache_read_tokens,steps,rounds,provider,model_requested,model_used,cost_usd,category
2026-11-30T10:00:00Z,handoff/a,vibe:a,SUCCESS,done,10,0,0,0,0,0,PASS,0,0,1,,,vibe:a,0,ui
2026-11-30T11:00:00Z,handoff/b,vibe:a,SUCCESS,done,10,0,0,0,0,0,PASS,0,0,1,,,vibe:a,0,ui
2026-12-10T10:00:00Z,handoff/c,vibe:a,SUCCESS,done,10,0,0,0,0,0,FAIL,0,0,1,,,vibe:a,0,ui
2026-12-10T11:00:00Z,handoff/d,vibe:a,SUCCESS,done,10,0,0,0,0,0,PASS,0,0,1,,,vibe:a,0,ui
2026-12-10T12:00:00Z,handoff/e,vibe:b,SUCCESS,done,50,0,0,0,0,0,PASS,0,0,1,,,vibe:b,0,ui
2026-12-10T13:00:00Z,handoff/f,vibe:b,SUCCESS,done,50,0,0,0,0,0,PASS,0,0,1,,,vibe:b,0,ui
2026-12-10T14:00:00Z,handoff/g,vibe:b,SUCCESS,done,50,0,0,0,0,0,PASS,0,0,1,,,vibe:b,0,ui
2026-12-10T15:00:00Z,handoff/h,agy:x,SUCCESS,done,20,0,0,0,0,0,PASS,0,0,1,,,agy:x,0,ui
2026-12-10T16:00:00Z,handoff/i,agy:x,SUCCESS,done,20,0,0,0,0,0,PASS,0,0,1,,,agy:x,0,ui
2026-12-10T17:00:00Z,handoff/j,vibe:a,SUCCESS,done,30,0,0,0,0,0,PASS,0,0,1,,,vibe:a,0,tests
2026-12-10T18:00:00Z,handoff/k,vibe:a,SUCCESS,done,30,0,0,0,0,0,FAIL,0,0,1,,,vibe:a,0,tests
2026-12-10T19:00:00Z,handoff/l,vibe:a,SUCCESS,done,30,0,0,0,0,0,FAIL,0,0,1,,,vibe:a,0,tests
2026-12-10T20:00:00Z,handoff/m,vibe:a,SUCCESS,done,10,0,0,0,0,0,PASS,0,0,1,,,vibe:a,0
CSV

json="$(cd "$repo" && "$ROOT/bin/handoff-report" --json 2>/dev/null)" || json=""

check() {
  local name="$1" filter="$2" want="$3" got
  got="$(printf '%s' "$json" | jq -r "$filter" 2>/dev/null)"
  if [[ -n "$json" && "$got" == "$want" ]]; then
    printf 'ok   %s\n' "$name"
    PASS=$((PASS + 1))
  else
    printf 'FAIL %s\n' "$name"
    printf '%s\n' "$json" | jq . | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
}

check "report groups runs by category" \
  '[ (.categories[] | select(.category == "ui" and .model == "vibe:a")
      | "\(.runs)|\(.passed)|\(.pass_rate)"),
     (.categories[] | select(.category == "general") | "general=\(.runs)") ]
   | join(" ")' \
  "4|3|75 general=1"

check "report picks per category from 3+ runs" \
  '[ (.picks[] | select(.category == "ui") | "\(.model) \(.reason)"),
     ([.picks[] | select(.category == "tests")] | length | tostring),
     ([.picks[] | select(.category == "general")] | length | tostring) ]
   | join(" / ")' \
  "vibe:b 100% of 3 runs, weighted 100% / 0 / 0"

check "report lists a category with one model as single" \
  '[.single[] | select(.category == "tests") | .model] | join(" ")' \
  "vibe:a"

check "report keeps weekly history per model" \
  '[.history[] | select(.model == "vibe:a") | "\(.week)=\(.runs)"] | join(" ")' \
  "2026-11-30=2 2026-12-07=6"
