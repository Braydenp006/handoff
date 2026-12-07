# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# A weighted score covers the fixtures a model never ran: passing the easy and
# medium fixtures of a category must not read as a perfect score while its hard
# fixture went untouched.
repo="$(new_repo)"
state="$(mktemp -d)"
fixtures="$(mktemp -d)"
TMPDIRS+=("$state" "$fixtures")

for cat in covw covy; do
  mkdir -p "$fixtures/$cat/easy1" "$fixtures/$cat/med" "$fixtures/$cat/hard"
  printf '{"difficulty": "easy"}\n' >"$fixtures/$cat/easy1/meta.json"
  printf '{"difficulty": "medium"}\n' >"$fixtures/$cat/med/meta.json"
  printf '{"difficulty": "hard"}\n' >"$fixtures/$cat/hard/meta.json"
done

suites="$state/handoff/suites/suite-1"
for cat in covw covy; do
  for fixture in easy1 med hard; do
    mkdir -p "$suites/$cat-$fixture/.handoff"
  done
done

# The ledger names the suite repos; the fixture meta.json files above say what a
# pass in one of them weighs.
{
  printf 'timestamp,repo,worker,provider,model,cost_usd,total_tokens,acceptance\n'
  n=0
  for cat in covw covy; do
    for fixture in easy1 med hard; do
      n=$((n + 1))
      printf '2026-12-10T0%d:00:00Z,%s/%s-%s,vibe,vibe,a,0,100,PASS\n' \
        "$n" "$suites" "$cat" "$fixture"
    done
  done
} >"$state/handoff/spend.csv"

# All passes, so what a model scores is decided by the fixtures it ran.
usage_rows() { # usage_rows <suite> <model> <samples> [<model> <samples>...]
  local suite="$1" dir="$suites/$1" cat="${1%%-*}" model samples i slug n=0
  shift
  printf 'timestamp,branch,model,worker_status,duration_s,total_tokens,acceptance,cost_usd,category\n' \
    >"$dir/.handoff/usage.csv"
  while (($# >= 2)); do
    model="$1" samples="$2"
    shift 2
    slug="${model//:/}"
    for ((i = 1; i <= samples; i++)); do
      n=$((n + 1))
      printf '2026-12-10T10:%02d:00Z,handoff/%s-%d,%s,done,10,100,PASS,0,%s\n' \
        "$n" "$slug" "$i" "$model" "$cat" >>"$dir/.handoff/usage.csv"
    done
  done
}

usage_rows covw-easy1 vibe:a 3 vibe:b 3
usage_rows covw-med vibe:a 3 vibe:b 3
usage_rows covw-hard vibe:a 3
usage_rows covy-easy1 vibe:b 3 vibe:c 3
usage_rows covy-med vibe:b 3
usage_rows covy-hard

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

check "report scores a model that ran every fixture of a category at 100%" \
  '[.picks[] | select(.category == "covw")
     | "\(.model) \(.weighted_pass_rate) \((.reason | test("not run")) | tostring)"] | join(" / ")' \
  "vibe:a 100 false"

check "report charges the fixture samples a model never ran" \
  '[.picks[] | select(.category == "covy")
     | "\(.model) \(.weighted_pass_rate) \((.reason | endswith("(3 fixture sample(s) not run)")) | tostring)"] | join(" / ")' \
  "vibe:b 42 true"

check "report ranks a model that ran the hard fixture above one that skipped it" \
  '[.picks[] | select(.category == "covw") | .model] | join(" ")' \
  "vibe:a"
