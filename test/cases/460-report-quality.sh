# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

repo="$(new_repo)"
mkdir -p "$repo/.handoff"
cat >"$repo/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,agy_status,worker_status,duration_s,input_tokens,output_tokens,thinking_tokens,total_tokens,files_changed,acceptance,cache_read_tokens,steps,rounds,provider,model_requested,model_used,cost_usd,category,stop
2026-12-10T10:00:00Z,b1,vibe:a,SUCCESS,done,10,0,0,0,100,0,PASS,0,0,1,,,vibe:a,0,ui,passed
2026-12-10T10:01:00Z,b2,vibe:a,SUCCESS,done,10,0,0,0,100,0,PASS,0,0,1,,,vibe:a,0,ui,passed
2026-12-10T10:02:00Z,b3,vibe:a,SUCCESS,done,10,0,0,0,100,0,PASS,0,0,1,,,vibe:a,0,ui,passed
2026-12-10T10:03:00Z,b4,vibe:a,SUCCESS,done,10,0,0,0,100,0,PASS,0,0,1,,,vibe:a,0,ui,passed
2026-12-10T10:04:00Z,b5,vibe:a,SUCCESS,done,10,0,0,0,100,0,PASS,0,0,1,,,vibe:a,0,ui,passed
2026-12-10T10:05:00Z,b6,vibe:a,SUCCESS,done,10,0,0,0,100,0,PASS,0,0,1,,,vibe:a,0,ui,passed
2026-12-10T10:06:00Z,b7,vibe:a,SUCCESS,done,10,0,0,0,100,0,PASS,0,0,1,,,vibe:a,0,ui,passed
2026-12-10T10:07:00Z,b8,vibe:a,SUCCESS,done,10,0,0,0,100,0,PASS,0,0,1,,,vibe:a,0,ui,passed
2026-12-10T10:08:00Z,b9,vibe:a,SUCCESS,done,10,0,0,0,100,0,SKIPPED (worker failed or not done),0,0,1,,,vibe:a,0,ui,turn_limit
2026-12-10T10:09:00Z,b10,vibe:a,SUCCESS,done,10,0,0,0,100,0,FAIL (exit 1),0,0,1,,,vibe:a,0,ui,
CSV
cat >"$repo/.handoff/marks.csv" <<'CSV'
timestamp,branch,verdict,note
2026-12-10T11:00:00Z,b1,clean,
2026-12-10T11:01:00Z,b2,fixed,
2026-12-10T11:02:00Z,b2,clean,
2026-12-10T11:03:00Z,b3,rejected,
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
    printf '%s\n' "$json" | jq '.groups[] | select(.model == "vibe:a")' | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
}

check "report says why runs stopped" \
  '.groups[] | select(.model == "vibe:a") | .stops
   | "\(.passed) \(.turn_limit) \(.failed_check) \(.timeout) \(.error) \(.unknown)"' \
  "8 1 1 0 0 0"

check "report prices a success" \
  '.groups[] | select(.model == "vibe:a") | "\(.tokens_per_pass) \(.seconds_per_pass)"' \
  "125 13"

check "report gives a pass-rate range" \
  '.groups[] | select(.model == "vibe:a") | "\(.pass_low) \(.pass_high)"' \
  "49 95"

check "report counts review verdicts, newest wins" \
  '.groups[] | select(.model == "vibe:a") | .marks
   | "\(.clean) \(.fixed) \(.rejected) \(.reviewed)"' \
  "2 0 1 3"
