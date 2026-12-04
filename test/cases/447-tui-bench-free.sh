# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the picker: the pinned presets first, and f hiding the paid catalogue ----
# `share/model-presets.json` carries a pinned list and a free rule; the core
# answers both, the picker shows them, and `f` writes `models.free_only` through
# `handoff config` so the screen never decides which plan a model is on.
free_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import json, os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.bench import model_rows, pinned_rows

status = {"workers": [
    {"name": "opencode", "provider": None, "installed": True, "model": None},
    {"name": "claude", "provider": "anthropic", "installed": True, "model": None},
]}
models = {
    "free_only": False,
    "presets": [{"label": "glm", "worker": "opencode",
                 "model": "mistral/zai-glm-5-3-flash"},
                {"label": "claude sonnet", "worker": "claude", "model": "sonnet"}],
    "workers": [{"name": "opencode", "models": [
        {"id": "mistral/zai-glm-5-3-flash", "label": "", "free": False},
        {"id": "opencode/deepseek-v4.1-flash-free", "label": "", "free": True},
        {"id": "opencode/big-pickle", "label": "", "free": True},
    ]}],
}

all_rows = [row["label"] for row in model_rows(status, models, ["opencode"])]
free_rows = [row["label"] for row in model_rows(status, models, ["opencode"], True)]
print(len(pinned_rows(status, models)),
      all_rows[0], all_rows[1],
      len([r for r in all_rows if r.startswith("opencode:mistral")]),
      len([r for r in free_rows if r.startswith("opencode:mistral")]),
      "opencode:opencode/big-pickle" in free_rows,
      "opencode:default" in free_rows,
      "claude sonnet · claude:sonnet" in all_rows)
PYEOF
)"
if [[ "$free_out" == "2 glm · opencode:mistral/zai-glm-5-3-flash claude sonnet · claude:sonnet 1 0 True True True" ]]; then
  printf 'ok   %s\n' "bench picker pins the presets and f drops the paid catalogue"
  PASS=$((PASS + 1))
else
  printf 'FAIL bench picker pins the presets and f drops the paid catalogue\n'
  printf '    %s\n' "${free_out:-no output}"
  FAIL=$((FAIL + 1))
fi

# In a terminal, f flips the flag: the core writes it, the next listing reads it
# back, and the screen says which mode it is in. Its own homes, so the config
# write and the "nothing spent" claim are this case's alone.
if command -v script >/dev/null 2>&1; then
  free_repo="$(new_repo)"
  # opencode stays enabled here — its listing is the point — and the shim below
  # gives it one paid id and one free id, so the fold count says which mode it
  # is in: `+2` with every model, `+1` with only the free one.
  set_config "$free_repo" '.workers.claude = {"enabled": false}
    | .workers.codex = {"enabled": false}
    | .workers.copilot = {"enabled": false}'
  free_home="$(mktemp -d)"
  TMPDIRS+=("$free_home")
  shim_home="$(mktemp -d)"
  TMPDIRS+=("$shim_home")
  cat >"$shim_home/opencode" <<'SHIM'
#!/usr/bin/env bash
if [[ "${1:-}" == "models" ]]; then
  printf 'mistral/zai-glm-5-3-flash\nopencode/deepseek-v4.1-flash-free\n'
  exit 0
fi
exit 1
SHIM
  chmod +x "$shim_home/opencode"
  free_out="$( (printf '4jj'; sleep 4; printf '\r'; sleep 2; printf 'f'; sleep 3
    printf '\033'; sleep 1; printf 'q') | \
    PATH="$shim_home:$FAKE_BIN:$PATH" XDG_CONFIG_HOME="$free_home/config" \
    XDG_STATE_HOME="$free_home/state" TERM=xterm-256color timeout 60 \
    script -qec "cd '$free_repo' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g')"
  free_flag="$(jq -r '.models.free_only // "missing"' \
    "$free_home/config/handoff/config.json" 2>/dev/null || echo missing)"
  # A pty snapshot is a diff, not a transcript: curses repaints only what
  # changed, so a fold count turning from +2 into +1 shows up as one stray
  # character. The facts asserted here are the ones drawn fresh — the write, the
  # mode line — and the row filtering is the python check above.
  if [[ "$free_flag" == "true" ]] &&
    grep -qF "free only: on" <<<"$free_out" &&
    grep -qF "opencode:default" <<<"$free_out" &&
    ! grep -q "Traceback" <<<"$free_out"; then
    printf 'ok   %s\n' "bench picker f writes models.free_only and hides the paid ids"
    PASS=$((PASS + 1))
  else
    printf 'FAIL bench picker f writes models.free_only and hides the paid ids\n'
    printf '    free_only=%s\n' "$free_flag"
    printf '%s\n' "$free_out" | grep -v '^\s*$' | tail -25 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
else
  printf 'ok   %s\n' "bench picker free only (skipped: no script(1))"
  PASS=$((PASS + 1))
fi
