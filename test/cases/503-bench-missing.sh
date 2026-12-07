# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- benchmark missing: what a worker:model pair is still short of ------------
# Every fixture a sweep runs keeps its rows in a sandbox under
# XDG_STATE_HOME/handoff/suites/<id>/<category>-<name>/.handoff/usage.csv, so
# `missing` reads those rows instead of asking for a new run.

mis_home="$(mktemp -d)"
TMPDIRS+=("$mis_home")
mis_suites="$(mktemp -d)"
TMPDIRS+=("$mis_suites")
mis_state="$mis_home/state"

mkdir -p "$mis_suites/a/one" "$mis_suites/b/two"
printf '{"category": "a", "name": "one", "difficulty": "easy"}\n' \
  >"$mis_suites/a/one/meta.json"
printf '{"category": "b", "name": "two", "difficulty": "easy"}\n' \
  >"$mis_suites/b/two/meta.json"

# A usage.csv with a header and one row per pair; the third column carries
# `worker:model`, which is what `missing` matches on.
mis_rows() { # <csv> <pair...>
  local csv="$1" pair
  shift
  {
    printf 'ts,cwd,model,exit\n'
    for pair in "$@"; do printf '2026-01-01T00:00:00Z,/tmp/r,%s,0\n' "$pair"; done
  } >"$csv"
}
mkdir -p "$mis_state/handoff/suites/s1/a-one/.handoff" \
  "$mis_state/handoff/suites/s1/b-two/.handoff"
mis_rows "$mis_state/handoff/suites/s1/a-one/.handoff/usage.csv" vibe:m1 vibe:m1 vibe:m1
mis_rows "$mis_state/handoff/suites/s1/b-two/.handoff/usage.csv" vibe:m1 vibe:other

mis_run() { # <command...> — the CLI against these fixtures and this state
  env "XDG_CONFIG_HOME=$mis_home/config" "XDG_CACHE_HOME=$mis_home/cache" \
    "XDG_STATE_HOME=$mis_state" "HANDOFF_SUITES_DIR=$mis_suites" "$@"
}

# --json lists only the fixtures that need runs: a/one has its three samples,
# b/two has one of three, so two are missing and only b/two is named.
set +e
mis_run "$HANDOFF" benchmark missing --workers vibe --models m1 --json \
  >"$mis_home/missing.json" 2>&1
mis_rc=$?
set -e
mis_want='[{"fixture":"b/two","have":1,"need":2}]'
mis_got="$(jq -c '.fixtures' <"$mis_home/missing.json" 2>/dev/null)"
mis_samples="$(jq -r '.samples' <"$mis_home/missing.json" 2>/dev/null)"
if [[ "$mis_rc" -eq 0 && "$mis_got" == "$mis_want" && "$mis_samples" == 2 ]]; then
  printf 'ok   %s\n' "benchmark missing --json names only the fixture short of runs"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark missing --json names only the fixture short of runs: exit %s\n' \
    "$mis_rc"
  sed 's/^/    /' <"$mis_home/missing.json" | head -10
  FAIL=$((FAIL + 1))
fi

# --min 1: one sample is enough, so nothing is missing and the text says so.
set +e
mis_run "$HANDOFF" benchmark missing --workers vibe --models m1 --min 1 \
  >"$mis_home/min.txt" 2>&1
mis_rc=$?
set -e
if [[ "$mis_rc" -eq 0 ]] && grep -qxF 'nothing missing for vibe:m1' "$mis_home/min.txt"; then
  printf 'ok   %s\n' "benchmark missing --min 1 says nothing is missing"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark missing --min 1 says nothing is missing: exit %s\n' "$mis_rc"
  sed 's/^/    /' <"$mis_home/min.txt" | head -10
  FAIL=$((FAIL + 1))
fi

# One worker and one model only: a list is refused with exit 3.
set +e
mis_run "$HANDOFF" benchmark missing --workers vibe,x --models m1 \
  >"$mis_home/list.txt" 2>&1
mis_rc=$?
set -e
if [[ "$mis_rc" -eq 3 ]] &&
  grep -qF 'error: missing needs one --workers and one --models' "$mis_home/list.txt"; then
  printf 'ok   %s\n' "benchmark missing --workers vibe,x exits 3 with the message"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark missing --workers vibe,x exits 3 with the message: exit %s\n' \
    "$mis_rc"
  sed 's/^/    /' <"$mis_home/list.txt" | head -10
  FAIL=$((FAIL + 1))
fi
