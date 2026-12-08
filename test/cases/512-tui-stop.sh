# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the TUI stops sweeps through the core, not by signalling one pid ---------
# `x` used to terminate the process it started, which left every worker running
# and did nothing at all for a sweep a reopened TUI had not started. It now asks
# the core, which walks the markers: by a sweep's id, or by the pid of the
# benchmark process, and every worker under it goes with it.
STOP_SUITES="${XDG_STATE_HOME:-$HOME/.local/state}/handoff/suites"
STOP_LEFTOVER=()

# A sweep stand-in: a bash whose $0 contains "benchmark" and one plain child.
stop_fake_sweep() { # -> sets STOP_PID and STOP_KIDS
  setsid bash -c 'sleep 300 & wait' handoff benchmark &
  STOP_PID=$!
  STOP_LEFTOVER+=("$STOP_PID")
  sleep 0.3
  STOP_KIDS="$(ps -o pid= --ppid "$STOP_PID" | tr -d ' ')"
  for p in $STOP_KIDS; do STOP_LEFTOVER+=("$p"); done
}

stop_write_marker() { # <id> <pid>
  mkdir -p "$STOP_SUITES/$1"
  jq -n --argjson pid "$2" --argjson started "$(date +%s)" \
    '{pid: $pid, total: 1, started: $started, suite: "test"}' \
    >"$STOP_SUITES/$1/suite.running"
}

stop_alive() { kill -0 "$1" 2>/dev/null; }

# --- the core call the TUI's x makes, by a sweep's id -----------------------
stop_fake_sweep
stop_write_marker suite-tui "$STOP_PID"
out="$(cd / && STOP_TARGET=suite-tui HANDOFF_BIN="$HANDOFF" LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui import paths
paths.set_entry(os.environ["HANDOFF_BIN"])
from tui.core import stop_sweeps

ok, msg = stop_sweeps(os.environ["STOP_TARGET"])
print(f"{ok} {msg}")
PYEOF
)"
missing=""
grep -qxF 'True stopped suite-tui (2 process(es))' <<<"$out" || missing+="the stop message "
stop_alive "$STOP_PID" && missing+="the sweep pid "
for p in $STOP_KIDS; do stop_alive "$p" && missing+="child $p "; done
[[ -f "$STOP_SUITES/suite-tui/suite.running" ]] && missing+="the marker "
if [[ -z "$missing" ]]; then
  printf 'ok   %s\n' "stop_sweeps(<id>) says stopped, and the sweep and its worker are gone"
  PASS=$((PASS + 1))
else
  printf 'FAIL stop_sweeps(<id>) left %s (got: %s)\n' "$missing" "$out"
  FAIL=$((FAIL + 1))
fi

# --- the same call with the pid of the benchmark process, as an int ---------
stop_fake_sweep
stop_write_marker suite-tui-pid "$STOP_PID"
out="$(cd / && STOP_TARGET="$STOP_PID" HANDOFF_BIN="$HANDOFF" LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui import paths
paths.set_entry(os.environ["HANDOFF_BIN"])
from tui.core import stop_sweeps

ok, msg = stop_sweeps(int(os.environ["STOP_TARGET"]))
print(f"{ok} {msg}")
PYEOF
)"
missing=""
grep -qxF 'True stopped suite-tui-pid (2 process(es))' <<<"$out" || missing+="the stop message "
stop_alive "$STOP_PID" && missing+="the sweep pid "
for p in $STOP_KIDS; do stop_alive "$p" && missing+="child $p "; done
if [[ -z "$missing" ]]; then
  printf 'ok   %s\n' "stop_sweeps(<pid>) takes an int pid and stops that sweep"
  PASS=$((PASS + 1))
else
  printf 'FAIL stop_sweeps(<pid>) left %s (got: %s)\n' "$missing" "$out"
  FAIL=$((FAIL + 1))
fi

# --- a target that matches nothing is a failure the TUI can show ------------
out="$(cd / && HANDOFF_BIN="$HANDOFF" LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui import paths
paths.set_entry(os.environ["HANDOFF_BIN"])
from tui.core import stop_sweeps

ok, msg = stop_sweeps("nope")
print(f"{ok} {msg}")
PYEOF
)"
if grep -qxF 'False no running sweep: nope' <<<"$out"; then
  printf 'ok   %s\n' "stop_sweeps(<unknown>) is false with the core's own line, minus error:"
  PASS=$((PASS + 1))
else
  printf 'FAIL stop_sweeps(<unknown>) said: %s\n' "$out"
  FAIL=$((FAIL + 1))
fi

# --- the Overview says how to stop a sweep, and only while one is running ---
sweep_note() { # <state> -> the sweep section, unstyled
  STATE="$1" LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.style import plain
from tui.views import sweep_lines

sweeps = [{"suite": "api", "state": os.environ["STATE"], "done": 1,
           "total": 9, "elapsed_s": 5}]
for line in sweep_lines(sweeps, 60):
    print(plain(line))
PYEOF
}

running_note="$(sweep_note running)"
done_note="$(sweep_note done)"
missing=""
grep -qF 'x twice stops' <<<"$running_note" || missing+="the hint while running "
grep -qF 'x twice stops' <<<"$done_note" && missing+="still hinted once done "
if [[ -z "$missing" ]]; then
  printf 'ok   %s\n' "the sweep section hints x twice while a sweep runs, and not after"
  PASS=$((PASS + 1))
else
  printf 'FAIL the sweep hint left %s\n' "$missing"
  sed 's/^/    /' <<<"$running_note$done_note"
  FAIL=$((FAIL + 1))
fi

# Nothing this file started may outlive it.
for p in "${STOP_LEFTOVER[@]}"; do
  kill -KILL "$p" 2>/dev/null || true
done
# The sweep dirs are shared state: a later file (440) asserts no sweep ran.
rm -rf "$STOP_SUITES"/suite-tui "$STOP_SUITES"/suite-tui-pid
