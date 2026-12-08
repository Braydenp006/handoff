# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- status --json carries the merged per-model timeout map -------------------
# The repo file sits over the machine file, so status shows both; and
# `config set timeouts.models.<model> default` drops a model's own limit, along
# with the empty timeouts group above it.

USER_CFG="$XDG_CONFIG_HOME/handoff/config.json"
rm -f "$USER_CFG"

cfg_set() { # <dir> [config args...]: one config edit inside the repo
  local dir="$1" rc=0
  shift
  set +e
  (cd "$dir" && "$HANDOFF" config "$@" >"$dir/set.txt" 2>&1)
  rc=$?
  set -e
  return "$rc"
}

check_status() { # <dir> <jq filter> <test name>: the filter must hold on status --json
  local dir="$1" filter="$2" label="$3" rc=0
  set +e
  (cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json \
    >"$dir/status.json" 2>"$dir/status.err")
  rc=$?
  set -e
  if [[ "$rc" -eq 0 ]] && jq -e "$filter" "$dir/status.json" >/dev/null 2>&1; then
    printf 'ok   %s\n' "$label"
    PASS=$((PASS + 1))
  else
    printf 'FAIL %s\n' "$label"
    sed 's/^/    /' "$dir/status.err" 2>/dev/null
    sed 's/^/    set: /' "$dir/set.txt" 2>/dev/null
    printf '    filter: %s (status exit %s)\n' "$filter" "$rc"
    FAIL=$((FAIL + 1))
  fi
}

name="the machine file's per-model timeout reaches status --json"
dir="$(new_repo)"
cfg_set "$dir" --user set timeouts.models.strata/q 0
check_status "$dir" '.config.timeouts.models["strata/q"] == 0' "$name"

name="a repo per-model timeout reaches status --json"
dir="$(new_repo)"
cfg_set "$dir" --user set timeouts.models.strata/q 0
cfg_set "$dir" set timeouts.models.m 600
check_status "$dir" \
  '.config.timeouts.models.m == 600 and .config.timeouts.models["strata/q"] == 0' "$name"

name="default removes a model's own timeout and the empty timeouts group"
dir="$(new_repo)"
cfg_set "$dir" --user set timeouts.models.strata/q 0
cfg_set "$dir" --user set timeouts.models.strata/q default
dropped=no
if [[ -f "$USER_CFG" ]] && jq -e 'has("timeouts") | not' "$USER_CFG" >/dev/null 2>&1; then
  dropped=yes
fi
set +e
(cd "$dir" && PATH="$FAKE_BIN:$PATH" "$HANDOFF" status --json \
  >"$dir/status.json" 2>"$dir/status.err")
status_rc=$?
set -e
gone=no
if jq -e '.config.timeouts.models | has("strata/q") | not' "$dir/status.json" >/dev/null 2>&1; then
  gone=yes
fi
if [[ "$dropped" == yes && "$gone" == yes && "$status_rc" -eq 0 ]]; then
  printf 'ok   %s\n' "$name"
  PASS=$((PASS + 1))
else
  printf 'FAIL %s\n' "$name"
  sed 's/^/    /' "$dir/set.txt" "$dir/status.err" 2>/dev/null
  sed 's/^/    user config: /' "$USER_CFG" 2>/dev/null
  printf '    timeouts key gone: %s, key gone from status: %s\n' "$dropped" "$gone"
  FAIL=$((FAIL + 1))
fi

name="without a per-model key the map is empty"
dir="$(new_repo)"
check_status "$dir" '.config.timeouts.models == {}' "$name"
