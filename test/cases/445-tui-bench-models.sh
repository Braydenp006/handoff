# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- the Benchmarks model picker: every id is a row, folded under its worker -
# `model_rows` used to keep eight ids per worker and the picker cut each label
# at 34 characters, so a long provider:model id was invisible. Nothing is
# capped or clipped now, and the ids fold under a head row per worker.
models_out="$(LIB="$ROOT/lib" python3 - <<'PYEOF'
import os, sys
sys.path.insert(0, os.environ["LIB"])
from tui.bench import group_rows, model_rows

doc = {"workers": [{"name": "opencode", "provider": None, "installed": True,
                    "model": None}]}
ids = ["mistral/zai-glm-5-3-flash", "mistral/deepseek-v4-1-flash-1017"]
ids += [f"mistral/m{n}" for n in range(18)]
listing = {"workers": [{"name": "opencode",
                        "models": [{"id": model} for model in ids]}]}

rows = model_rows(doc, listing, ["opencode"])
labels = [row["label"] for row in rows]
folded = group_rows(rows, [])
opened = group_rows(rows, ["opencode"])
print(len(rows), labels[0],
      "opencode:mistral/deepseek-v4-1-flash-1017" in labels,
      any("\u2026" in label for label in labels),
      len(folded), folded[0]["more"], len(opened))
PYEOF
)"
if [[ "$models_out" == "21 opencode:default True False 1 20 21" ]]; then
  printf 'ok   %s\n' "bench model_rows lists every id and folds them by worker"
  PASS=$((PASS + 1))
else
  printf 'FAIL bench model_rows lists every id and folds them by worker\n'
  printf '    %s\n' "${models_out:-no output}"
  FAIL=$((FAIL + 1))
fi

# The picker in a terminal: one line per worker, and the ids only under the
# worker the cursor opened. agy lists two ids, so its head says +2 folded and
# its ids appear only after l (the marker written between the two sleeps is the
# frame boundary). enter on the preset plans it; nothing is spent before y.
if command -v script >/dev/null 2>&1; then
  model_repo="$(new_repo)"
  set_config "$model_repo" '.workers.claude = {"enabled": false}
    | .workers.codex = {"enabled": false}
    | .workers.copilot = {"enabled": false}
    | .workers.opencode = {"enabled": false}'
  # `handoff models` asks every installed CLI at once, and the real
  # `opencode models` takes about twenty seconds here: one slow CLI times the
  # whole listing out, so the picker draws no ids at all. That is the picker's
  # "ids not listed · u retries" path, not this case's subject, so a shim that
  # answers at once stands in for it (090-models owns the probe itself).
  shim="$(mktemp -d)"
  TMPDIRS+=("$shim")
  cat >"$shim/opencode" <<'SHIM'
#!/usr/bin/env bash
if [[ "${1:-}" == "models" ]]; then
  printf 'mistral/zai-glm-5-3-flash\nmistral/deepseek-v4-1-flash-1017\n'
  exit 0
fi
exit 1
SHIM
  chmod +x "$shim/opencode"
  # Its own state home: this case asserts nothing was spent, and every case in
  # the suite shares XDG_STATE_HOME, so a case that really runs a preset (440)
  # would otherwise leave a suite behind and fail this one.
  model_state="$(mktemp -d)"
  TMPDIRS+=("$model_state")
  # Its own config home with the pinned presets off (`models.presets` set to an
  # empty list replaces the shipped one): this case is about the worker rows and
  # the fold, and four preset rows above them would push them out of the window.
  model_conf="$(mktemp -d)"
  TMPDIRS+=("$model_conf")
  mkdir -p "$model_conf/handoff"
  printf '{"models": {"presets": []}}\n' >"$model_conf/handoff/config.json"
  frames="$(mktemp)"
  (printf '4jj'; sleep 4; printf '\r'; sleep 2
    printf '\n__FOLDED__\n' >>"$frames"; printf 'l'; sleep 2
    printf '\033'; sleep 1; printf 'q') | \
    PATH="$shim:$FAKE_BIN:$PATH" XDG_STATE_HOME="$model_state" \
    XDG_CONFIG_HOME="$model_conf" \
    TERM=xterm-256color timeout 60 \
    script -qec "cd '$model_repo' && '$ROOT/bin/handoff-tui'" /dev/null 2>&1 \
    >>"$frames"
  out="$(sed 's/\x1b\[[0-9;]*[a-zA-Z]//g' "$frames")"
  rm -f "$frames"
  before="${out%%__FOLDED__*}"
  after="${out#*__FOLDED__}"
  spent="$(find "$model_state/handoff/suites" -maxdepth 1 -name 'suite-*' \
    2>/dev/null | head -1 || true)"
  if grep -qF "agy:fake +2" <<<"$before" &&
    grep -qF "vibe:default" <<<"$before" &&
    grep -qF "worker:model" <<<"$out" &&
    ! grep -qF "agy:fake-high" <<<"$before" &&
    grep -qF "agy:fake-high" <<<"$after" &&
    ! grep -q "Traceback" <<<"$out" && [[ -z "$spent" ]]; then
    printf 'ok   %s\n' "bench picker folds a worker's ids until l opens it"
    PASS=$((PASS + 1))
  else
    printf "FAIL bench picker folds a worker's ids until l opens it\n"
    printf '%s\n' "$out" | grep -v '^\s*$' | tail -30 | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
else
  printf 'ok   %s\n' "bench picker folds its ids (skipped: no script(1))"
  PASS=$((PASS + 1))
fi

# 440 (the shipped presets) must still pass untouched: test/run.sh runs it
# beside this case, so a folded picker that broke enter on a preset shows
# there, not here.
