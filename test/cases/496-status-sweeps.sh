# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: the suite sweeps a status object reports ------------------------
# A sweep leaves a suite.running marker while it goes and a suite.json once it
# ends, both in the machine state dir. Nothing here calls a provider: the live
# pid is this shell, and the finished stamps are arithmetic on `date`.

# An epoch second as the ISO UTC stamp a finished sweep writes.
sweep_iso() {
  date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null ||
    date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null
}

sweep_repo="$(new_repo)"
export XDG_STATE_HOME="$(mktemp -d)"
sweep_suites="$XDG_STATE_HOME/handoff/suites"
sweep_now="$(date +%s)"

# A live sweep over 5 fixtures with 2 samples finished (the second dir holds
# nothing but its header).
mkdir -p "$sweep_suites/sweep_live/fx-a/.handoff" "$sweep_suites/sweep_live/fx-b/.handoff"
printf 'ts,fixture,ok\n1,a,1\n2,b,1\n' >"$sweep_suites/sweep_live/fx-a/.handoff/usage.csv"
printf 'ts,fixture,ok\n' >"$sweep_suites/sweep_live/fx-b/.handoff/usage.csv"
# The live pid is this shell's own: always alive, where a background sleep was
# found dead before `status` ran in the full suite.
sweep_pid=$$
cat >"$sweep_suites/sweep_live/suite.running" <<JSON
{"pid": $sweep_pid, "total": 5, "started": $((sweep_now - 40)), "suite": "hard"}
JSON

# A marker whose pid has already gone: nothing to report.
mkdir -p "$sweep_suites/sweep_dead/fx-a/.handoff"
printf 'ts,fixture,ok\n1,a,1\n' >"$sweep_suites/sweep_dead/fx-a/.handoff/usage.csv"
# A process that has already exited and been reaped: no kill, no wait on a sleep.
true &
sweep_dead_pid=$!
wait "$sweep_dead_pid" 2>/dev/null || true
cat >"$sweep_suites/sweep_dead/suite.running" <<JSON
{"pid": $sweep_dead_pid, "total": 5, "started": $((sweep_now - 90)), "suite": "hard"}
JSON

# One that finished just now, and one that finished two hours ago.
mkdir -p "$sweep_suites/sweep_fresh/fx-a/.handoff"
printf 'ts,fixture,ok\n1,a,1\n2,a,1\n3,a,1\n' >"$sweep_suites/sweep_fresh/fx-a/.handoff/usage.csv"
cat >"$sweep_suites/sweep_fresh/suite.json" <<JSON
{"suite": "hard", "started_at": "$(sweep_iso $((sweep_now - 100)))",
 "finished_at": "$(sweep_iso "$sweep_now")"}
JSON
mkdir -p "$sweep_suites/sweep_old/fx-a/.handoff"
printf 'ts,fixture,ok\n1,a,1\n' >"$sweep_suites/sweep_old/fx-a/.handoff/usage.csv"
cat >"$sweep_suites/sweep_old/suite.json" <<JSON
{"suite": "hard", "started_at": "$(sweep_iso $((sweep_now - 7300)))",
 "finished_at": "$(sweep_iso $((sweep_now - 7200)))"}
JSON

sweep_json="$(cd "$sweep_repo" && "$HANDOFF" status --json 2>/dev/null)"

if jq -e '(.sweeps | length) == 2
    and .sweeps[0].state == "running" and .sweeps[0].id == "sweep_live"
    and .sweeps[0].suite == "hard"
    and .sweeps[0].done == 2 and .sweeps[0].total == 5
    and .sweeps[0].elapsed_s >= 40 and .sweeps[0].elapsed_s < 90' <<<"$sweep_json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "status reports a live suite sweep with its samples so far"
  PASS=$((PASS + 1))
else
  printf 'FAIL status reports a live suite sweep\n'
  jq -c '.sweeps' <<<"$sweep_json" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

if jq -e '([.sweeps[].id] | index("sweep_dead")) == null
    and ([.sweeps[].id] | index("sweep_old")) == null
    and ([.sweeps[] | select(.id == "sweep_fresh" and .state == "done"
         and .suite == "hard" and .done == 3 and .total == 3
         and .elapsed_s == 100)] | length) == 1' <<<"$sweep_json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "status keeps a fresh finish and drops a dead or stale one"
  PASS=$((PASS + 1))
else
  printf 'FAIL status keeps a fresh finish and drops a dead or stale one\n'
  jq -c '.sweeps' <<<"$sweep_json" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# No suites dir at all: the key is there and empty.
export XDG_STATE_HOME="$(mktemp -d)"
sweep_none="$(cd "$sweep_repo" && "$HANDOFF" status --json 2>/dev/null)"
if jq -e '.sweeps == []' <<<"$sweep_none" >/dev/null 2>&1; then
  printf 'ok   %s\n' "status reports no sweeps when there is no suites dir"
  PASS=$((PASS + 1))
else
  printf 'FAIL status reports no sweeps when there is no suites dir\n'
  jq -c '.sweeps' <<<"$sweep_none" 2>/dev/null | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi
