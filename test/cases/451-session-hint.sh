# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the plugin's SessionStart hook: plan and delegate, on by default --------
# Whatever the hook prints lands in every Claude Code session. It must say the
# working style, offer `handoff init` only where a repo has no config, print
# nothing once the machine turned it off, and never fail a session.
hint_conf="$(mktemp -d)"
TMPDIRS+=("$hint_conf")
hint_bare="$(mktemp -d)"
TMPDIRS+=("$hint_bare")
git -C "$hint_bare" init -q
hint_repo="$(new_repo)"
hint_hook="$ROOT/bin/handoff-session-hint"

on_cfg="$(cd "$hint_repo" && XDG_CONFIG_HOME="$hint_conf" "$hint_hook")"; on_rc=$?
on_bare="$(cd "$hint_bare" && XDG_CONFIG_HOME="$hint_conf" "$hint_hook")"
(cd "$hint_repo" && XDG_CONFIG_HOME="$hint_conf" "$HANDOFF" config --user set session.hint false >/dev/null 2>&1)
off_out="$(cd "$hint_bare" && XDG_CONFIG_HOME="$hint_conf" "$hint_hook")"; off_rc=$?
status_off="$(cd "$hint_repo" && XDG_CONFIG_HOME="$hint_conf" "$HANDOFF" status --json | jq -r .session_hint)"
bad_rc=0
(cd "$hint_repo" && XDG_CONFIG_HOME="$hint_conf" "$HANDOFF" config --user set session.hint maybe >/dev/null 2>&1) || bad_rc=$?

if [[ "$on_rc" -eq 0 && "$off_rc" -eq 0 && -z "$off_out" && "$bad_rc" -eq 3 ]] &&
  grep -qF "plans and delegates by default" <<<"$on_cfg" &&
  ! grep -qF "handoff init" <<<"$on_cfg" &&
  grep -qF 'handoff init --yes' <<<"$on_bare" &&
  [[ "$status_off" == "false" ]] &&
  jq -e '.hooks.SessionStart[0].hooks[0].command | endswith("bin/handoff-session-hint")' \
    "$ROOT/hooks/hooks.json" >/dev/null; then
  printf 'ok   %s\n' "session hint says plan and delegate, offers init, and turns off"
  PASS=$((PASS + 1))
else
  printf 'FAIL session hint says plan and delegate, offers init, and turns off\n'
  printf '    rc on=%s off=%s bad=%s status=%s off_out=%s\n' "$on_rc" "$off_rc" "$bad_rc" "$status_off" "$off_out"
  printf '%s\n' "$on_bare" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# The bar under the title says which way it is set, and h flips it through the core.
hint_tui="$(cd "$hint_repo" && XDG_CONFIG_HOME="$hint_conf" LIB="$ROOT/lib" ENTRY="$ROOT/bin/handoff-tui" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui import paths
paths.set_entry(os.environ["ENTRY"])
from tui import views
from tui.core import status
from tui.screen import Screen
doc, _ = status()
print("BEFORE", views.session_banner(doc, 100))
screen = Screen()
screen.state["doc"] = doc
screen.config_action("--user", "set", "session.hint", "true")
doc, _ = status()
print("AFTER", doc.get("session_hint"))
print("NOW", views.session_banner(doc, 100))
PYEOF
)"
if grep -qF "BEFORE (False, ' ○ HANDOFF OFF" <<<"$hint_tui" &&
  grep -qF "AFTER True" <<<"$hint_tui" &&
  grep -qF "NOW (True, ' ● HANDOFF ON" <<<"$hint_tui"; then
  printf 'ok   %s\n' "overview shows the session hint and the core flips it"
  PASS=$((PASS + 1))
else
  printf 'FAIL overview shows the session hint and the core flips it\n'
  printf '%s\n' "$hint_tui" | grep -E "BEFORE|AFTER|NOW" | cut -c1-200 | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi
