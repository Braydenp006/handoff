# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- benchmark stop: a running sweep and every process under it -------------
# A sweep's samples run under `timeout`, which moves itself into its own process
# group, so stopping the sweep's group would leave its workers behind. `stop`
# walks the parent→child tree instead, and treats a marker whose pid is dead or
# is not a benchmark process as stale rather than killing an unrelated pid.
SUITES="${XDG_STATE_HOME:-$HOME/.local/state}/handoff/suites"
LEFTOVER=()

# A sweep stand-in: a bash whose $0 contains "benchmark", one plain child and one
# child in a process group of its own — what a sample's worker looks like.
fake_sweep() { # -> sets FAKE_PID and FAKE_KIDS
  setsid bash -c 'sleep 300 & setsid sleep 300 & wait' handoff benchmark &
  FAKE_PID=$!
  LEFTOVER+=("$FAKE_PID")
  sleep 0.3
  FAKE_KIDS="$(ps -o pid= --ppid "$FAKE_PID" | tr -d ' ')"
}

write_marker() { # <id> <pid>
  mkdir -p "$SUITES/$1"
  jq -n --argjson pid "$2" --argjson started "$(date +%s)" \
    '{pid: $pid, total: 1, started: $started, suite: "test"}' \
    >"$SUITES/$1/suite.running"
}

alive() { kill -0 "$1" 2>/dev/null; }

# --- a live sweep is stopped by id, with its workers ------------------------
fake_sweep
write_marker suite-live "$FAKE_PID"
rc=0
out="$(cd / && "$HANDOFF" benchmark stop suite-live 2>&1)" || rc=$?
missing=""
grep -qF 'stopped suite-live (3 process(es))' <<<"$out" || missing+="the stop line "
alive "$FAKE_PID" && missing+="the sweep pid "
for p in $FAKE_KIDS; do alive "$p" && missing+="child $p "; done
[[ -f "$SUITES/suite-live/suite.running" ]] && missing+="the marker "
if [[ $rc -eq 0 && -z "$missing" ]]; then
  printf 'ok   %s\n' "stop <id> kills the sweep and both of its workers"
  PASS=$((PASS + 1))
else
  printf 'FAIL stop <id> left %s (exit %s)\n' "${missing:-nothing}" "$rc"
  sed 's/^/    /' <<<"$out"
  FAIL=$((FAIL + 1))
fi

# --- a live sweep is stopped by its pid ------------------------------------
fake_sweep
write_marker suite-bypid "$FAKE_PID"
rc=0
out="$(cd / && "$HANDOFF" benchmark stop "$FAKE_PID" 2>&1)" || rc=$?
missing=""
grep -qF 'stopped suite-bypid' <<<"$out" || missing+="the stop line "
alive "$FAKE_PID" && missing+="the sweep pid "
for p in $FAKE_KIDS; do alive "$p" && missing+="child $p "; done
[[ -f "$SUITES/suite-bypid/suite.running" ]] && missing+="the marker "
if [[ $rc -eq 0 && -z "$missing" ]]; then
  printf 'ok   %s\n' "stop <pid> finds the marker by its pid and kills the sweep"
  PASS=$((PASS + 1))
else
  printf 'FAIL stop <pid> left %s (exit %s)\n' "${missing:-nothing}" "$rc"
  sed 's/^/    /' <<<"$out"
  FAIL=$((FAIL + 1))
fi

# --- a marker whose pid is not a benchmark process is stale -----------------
sleep 300 &
plain=$!
LEFTOVER+=("$plain")
sleep 0.2
write_marker suite-other "$plain"
rc=0
out="$(cd / && "$HANDOFF" benchmark stop 2>&1)" || rc=$?
missing=""
grep -qF 'stale suite-other: removed its marker' <<<"$out" || missing+="the stale line "
alive "$plain" || missing+="killed an unrelated pid "
[[ -f "$SUITES/suite-other/suite.running" ]] && missing+="the marker "
if [[ $rc -eq 0 && -z "$missing" ]]; then
  printf 'ok   %s\n' "a marker whose pid is not a sweep is stale, and its pid survives"
  PASS=$((PASS + 1))
else
  printf 'FAIL a stale marker left %s (exit %s)\n' "${missing:-nothing}" "$rc"
  sed 's/^/    /' <<<"$out"
  FAIL=$((FAIL + 1))
fi
kill "$plain" 2>/dev/null || true

# --- nothing to stop is not an error; a target that matches nothing is ------
rc=0
out="$(cd / && "$HANDOFF" benchmark stop 2>&1)" || rc=$?
if [[ $rc -eq 0 ]] && grep -qF 'no sweep is running' <<<"$out"; then
  printf 'ok   %s\n' "stop with no markers says no sweep is running and exits 0"
  PASS=$((PASS + 1))
else
  printf 'FAIL stop with no markers exits %s saying: %s\n' "$rc" "$out"
  FAIL=$((FAIL + 1))
fi

rc=0
err="$(cd / && "$HANDOFF" benchmark stop nope 2>&1 >/dev/null)" || rc=$?
if [[ $rc -eq 1 ]] && grep -qF 'no running sweep: nope' <<<"$err"; then
  printf 'ok   %s\n' "stop <unknown> exits 1 and names the target"
  PASS=$((PASS + 1))
else
  printf 'FAIL stop <unknown> exits %s saying: %s\n' "$rc" "$err"
  FAIL=$((FAIL + 1))
fi

# Nothing this file started may outlive it.
for p in "${LEFTOVER[@]}"; do
  kill -KILL "$p" 2>/dev/null || true
done
# The sweep dirs are shared state: a later file (440) asserts no sweep ran.
rm -rf "$SUITES"/suite-live "$SUITES"/suite-bypid "$SUITES"/suite-other
