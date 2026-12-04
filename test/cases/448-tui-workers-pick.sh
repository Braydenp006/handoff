# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the Workers view: the default worker is a pick, not a name to type ------
# `d` used to write the highlighted row, and `m` asked for a model id typed out
# from memory. Both are lists now: what the machine actually offers.
pick_view="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.views import view_workers

doc = {"config": {"default_worker": "vibe", "valid": True},
       "workers": [{"name": "agy", "installed": True, "ready": True,
                    "provider": "google"},
                   {"name": "vibe", "installed": True, "ready": True,
                    "provider": "mistral"}],
       "usage": {}}
state = {"worker_pick": {"kind": "default", "items": ["agy", "vibe"], "index": 1}}
print("\n".join(view_workers(doc, state, 80)))
PYEOF
)"
if grep -qF "CHOOSE THE DEFAULT WORKER" <<<"$pick_view" &&
  grep -qF "enter makes it the default" <<<"$pick_view" &&
  grep -qE '^ +▸ vibe$' <<<"$pick_view"; then
  printf 'ok   %s\n' "workers view draws the default-worker chooser"
  PASS=$((PASS + 1))
else
  printf 'FAIL workers view draws the default-worker chooser\n'
  printf '%s\n' "$pick_view" | tail -12 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# In a terminal: d opens the list, j moves to the second worker, enter writes it
# through `handoff config`, and the repo's own config says so afterwards.
if command -v script >/dev/null 2>&1; then
  pick_repo="$(new_repo)"
  pick_home="$(mktemp -d)"
  TMPDIRS+=("$pick_home")
  pick_out="$( (printf '2'; sleep 3; printf 'd'; sleep 2; printf 'j'; sleep 1
    printf '\r'; sleep 2; printf 'q') | \
    PATH="$FAKE_BIN:$PATH" XDG_CONFIG_HOME="$pick_home/config" \
    XDG_STATE_HOME="$pick_home/state" TERM=xterm-256color timeout 60 \
    script -qec "cd '$pick_repo' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  pick_default="$(jq -r '.default_worker // "missing"' "$pick_repo/.handoff.json" 2>/dev/null || echo missing)"
  # Which worker `j` lands on is the machine's business (every installed, ready
  # adapter is in the list), so it is read from the same status the screen drew.
  pick_second="$( (cd "$pick_repo" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json) \
    | jq -r '[.workers[] | select(.installed and (.ready != false)) | .name] | .[1] // ""')"
  if [[ -n "$pick_second" && "$pick_default" == "$pick_second" ]] &&
    grep -qF "CHOOSE THE DEFAULT WORKER" <<<"$pick_out" &&
    grep -qF "makes it the default" <<<"$pick_out" &&
    ! grep -q "Traceback" <<<"$pick_out"; then
    printf 'ok   %s\n' "workers view d picks the default worker from a list"
    PASS=$((PASS + 1))
  else
    printf 'FAIL workers view d picks the default worker from a list\n'
    printf '    default_worker=%s\n' "$pick_default"
    printf '%s\n' "$pick_out" | grep -v '^\s*$' | tail -20 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
else
  printf 'ok   %s\n' "workers view default picker (skipped: no script(1))"
  PASS=$((PASS + 1))
fi
