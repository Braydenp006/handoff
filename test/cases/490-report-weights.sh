# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# Global mode with a private state dir: the ledger names suite-style repos, and
# the fixture meta.json files decide what a pass in a suite repo weighs.
repo="$(new_repo)"
state="$(mktemp -d)"
fixtures="$(mktemp -d)"
TMPDIRS+=("$state" "$fixtures")

mkdir -p "$fixtures/benchw/hard" "$fixtures/benchw/light"
printf '{"difficulty": "hard"}\n' >"$fixtures/benchw/hard/meta.json"
printf '{"difficulty": "easy"}\n' >"$fixtures/benchw/light/meta.json"

suites="$state/handoff/suites/suite-1"
mkdir -p "$suites/benchw-hard/.handoff" "$suites/benchw-light/.handoff" \
  "$suites/docsw-misc/.handoff"

cat >"$state/handoff/spend.csv" <<CSV
timestamp,repo,worker,provider,model,cost_usd,total_tokens,acceptance
2026-12-10T10:00:00Z,$suites/benchw-hard,vibe,vibe,a,0,100,PASS
2026-12-10T11:00:00Z,$suites/benchw-light,vibe,vibe,a,0,100,PASS
2026-12-10T12:00:00Z,$suites/docsw-misc,vibe,vibe,a,0,100,PASS
CSV

# Two passes on the hard fixture, and a worker that never ran: the SKIPPED row
# has no tokens, so it is not a run.
cat >"$suites/benchw-hard/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,worker_status,duration_s,total_tokens,acceptance,cost_usd,category
2026-12-10T10:00:00Z,handoff/a,vibe:hard,done,10,100,PASS,0,benchw
2026-12-10T10:10:00Z,handoff/b,vibe:hard,done,10,100,PASS,0,benchw
2026-12-10T10:20:00Z,handoff/c,vibe:hard,,,,0,SKIPPED,0,benchw
2026-12-10T10:30:00Z,handoff/d,vibe:light,done,10,100,FAIL,0,benchw
CSV

# The light model passes more rows, but only on the easy fixture, and it fails
# the hard one the other model passes twice.
cat >"$suites/benchw-light/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,worker_status,duration_s,total_tokens,acceptance,cost_usd,category
2026-12-10T11:00:00Z,handoff/e,vibe:hard,done,10,100,FAIL,0,benchw
2026-12-10T11:10:00Z,handoff/f,vibe:light,done,10,100,PASS,0,benchw
2026-12-10T11:20:00Z,handoff/g,vibe:light,done,10,100,PASS,0,benchw
2026-12-10T11:30:00Z,handoff/h,vibe:light,done,10,100,PASS,0,benchw
CSV

# One model with enough runs is not a comparison, so this category is `single`.
cat >"$suites/docsw-misc/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,worker_status,duration_s,total_tokens,acceptance,cost_usd,category
2026-12-10T12:00:00Z,handoff/h,vibe:solo,done,10,100,PASS,0,docsw
2026-12-10T12:10:00Z,handoff/i,vibe:solo,done,10,100,PASS,0,docsw
2026-12-10T12:20:00Z,handoff/j,vibe:solo,done,10,100,FAIL,0,docsw
CSV

json="$(cd "$repo" &&
  HANDOFF_SUITES_DIR="$fixtures" XDG_STATE_HOME="$state" \
    "$ROOT/bin/handoff-report" --global --json 2>/dev/null)" || json=""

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

check "report does not count a row whose worker never ran" \
  '[.picks[] | select(.category == "benchw" and .model == "vibe:hard")
     | "\(.runs)|\(.pass_rate)"] | join(" ")' \
  "3|66"

check "report weights a pass by the difficulty of its fixture" \
  '[.picks[] | select(.category == "benchw")
     | "\(.model) \(.reason) \(.pass_rate) \(.weighted_pass_rate) \(.candidates)"]
   | join(" / ")' \
  "vibe:hard 66% of 3 runs, weighted 53% (3 fixture sample(s) not run) 66 53 2"

check "report lists a category with one model as single, not as a pick" \
  '[ ([.single[] | select(.category == "docsw")
       | "\(.model) \(.runs) \(.pass_rate)"] | join(" ")),
     ([.picks[] | select(.category == "docsw")] | length | tostring) ]
   | join(" / ")' \
  "vibe:solo 3 66 / 0"
