# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

repo="$(new_repo)"
mkdir -p "$repo/.handoff"
cat >"$repo/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,agy_status,worker_status,duration_s,input_tokens,output_tokens,thinking_tokens,total_tokens,files_changed,acceptance,cache_read_tokens,steps,rounds,provider,model_requested,model_used,cost_usd,category
2026-12-01T10:00:00Z,handoff/a,vibe:a,SUCCESS,done,10,0,0,0,100,1,PASS,0,0,1,,,vibe:a,0,ui
2026-12-01T11:00:00Z,handoff/b,vibe:a,SUCCESS,done,10,0,0,0,100,1,PASS,0,0,1,,,vibe:a,0,ui
2026-12-02T10:00:00Z,handoff/c,vibe:a,SUCCESS,done,10,0,0,0,100,1,PASS,0,0,1,,,vibe:a,0,ui
2026-12-02T11:00:00Z,handoff/d,vibe:a,ERROR,not started,0,0,0,0,0,0,SKIPPED (worker failed or not done),0,0,1,,,vibe:a,0,ui
2026-12-02T12:00:00Z,handoff/e,vibe:a,ERROR,not started,0,0,0,0,0,0,SKIPPED (worker failed or not done),0,0,1,,,vibe:a,0,ui
2026-12-03T10:00:00Z,handoff/f,vibe:b,ERROR,not started,0,0,0,0,0,0,SKIPPED (worker failed or not done),0,0,1,,,vibe:b,0,ui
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

check "report groups skip runs whose worker never started" \
  '([.groups[] | select(.model == "vibe:a")] | .[0] | .runs == 3 and .passed == 3)
   and ([.groups[] | select(.model == "vibe:b")] | length == 0)' \
  "true"

check "report categories skip runs whose worker never started" \
  '([.categories[] | select(.category == "ui" and .model == "vibe:a")]
    | .[0].runs == 3)
   and ([.categories[] | select(.model == "vibe:b")] | length == 0)' \
  "true"

check "report history skips runs whose worker never started" \
  '[.history[] | select(.model == "vibe:a")] | map(.runs) | add == 3' \
  "true"

check "report recent still lists the runs whose worker never started" \
  '[.recent[] | select(.model == "vibe:a"
                       and (.acceptance | startswith("SKIPPED")))] | length == 2' \
  "true"
