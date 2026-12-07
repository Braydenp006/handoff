# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# Boot must not wait on status: the first frame is drawn while it loads.
boot_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys, threading, time
sys.path.insert(0, os.environ["LIB"])
import tui.screen as scr

gate = threading.Event()
def slow_status():
    gate.wait(5)
    return {"quota": {}}, None
scr.status = slow_status
scr.load_defaults = lambda state: None
screen = scr.Screen()
start = time.time()
screen.first_load()
print("FAST", time.time() - start < 1, screen.state["loading"], screen.state.get("doc"))
gate.set()
for _ in range(100):
    if screen.state.get("pending") is not None:
        break
    time.sleep(0.02)
screen.adopt()
print("DONE", screen.state["loading"], screen.state["doc"] == {"quota": {}}, screen.state["quota_at"])
PYEOF
)"
if grep -qxF "FAST True True None" <<<"$boot_out" && grep -qxF "DONE False True 0.0" <<<"$boot_out"; then
  printf 'ok   %s\n' "the TUI draws before status answers, then adopts it"
  PASS=$((PASS + 1))
else
  printf 'FAIL the TUI draws before status answers, then adopts it\n'
  printf '%s\n' "$boot_out" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi
