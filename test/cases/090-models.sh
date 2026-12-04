# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: handoff models ---------------------------------------------------
# Only two of the shipped CLIs publish a catalogue, and the wizard may not guess
# at the others: `claude models` is a prompt that spends a request. These cases
# keep discovery inside the adapter, and keep the honest answer honest.
mod_home="$(mktemp -d)"
TMPDIRS+=("$mod_home")
mod_env() {
  printf '%s\n' "XDG_CACHE_HOME=$mod_home/cache" "XDG_CONFIG_HOME=$mod_home/config" \
    "HANDOFF_MODELS_TIMEOUT=10" "PATH=$FAKE_BIN:/usr/bin:/bin"
}
if env $(mod_env) "$HANDOFF" models --json --worker agy >"$mod_home/agy.json" 2>&1 &&
  jq -e '.workers[0].source == "listed" and .workers[0].installed == true
    and (.workers[0].models | length) == 2
    and .workers[0].models[0].id == "fake-high"
    and .workers[0].models[0].label == "Fake (High)"' "$mod_home/agy.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "models reads a listing from the CLI that has one"
  PASS=$((PASS + 1))
else
  printf 'FAIL models reads a listing from the CLI that has one\n'
  head -3 "$mod_home/agy.json" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A catalogue moves in weeks: the second call answers from the cache, and
# --refresh is how a caller asks anyway.
if env $(mod_env) "$HANDOFF" models --json --worker agy |
  jq -e '.workers[0].cached == true' >/dev/null 2>&1 &&
  env $(mod_env) "$HANDOFF" models --json --worker agy --refresh |
  jq -e '.workers[0].cached == false and .workers[0].source == "listed"' >/dev/null 2>&1; then
  printf 'ok   %s\n' "models caches a listing and --refresh ignores the cache"
  PASS=$((PASS + 1))
else
  printf 'FAIL models caches a listing and --refresh ignores the cache\n'
  FAIL=$((FAIL + 1))
fi

# The four that cannot be asked answer with the way to do it instead. That is an
# answer, not an error: exit 0, the instructions, and no invented id. The prose
# is written to a file, not piped into `grep -q`: the presets block prints after
# the worker list, so grep exits on its match, handoff takes SIGPIPE, and
# `pipefail` reports the pipeline as failed even though the line was there.
if env $(mod_env) "$HANDOFF" models --json --worker vibe >"$mod_home/vibe.json" 2>&1 &&
  jq -e '.workers[0].source == "instructions"
    and (.workers[0].models | length) == 0
    and (.workers[0].instructions | test("workers.vibe.default"))' \
    "$mod_home/vibe.json" >/dev/null 2>&1 &&
  env $(mod_env) "$HANDOFF" models --worker vibe >"$mod_home/vibe.txt" 2>&1 &&
  grep -qF 'cannot be listed' "$mod_home/vibe.txt"; then
  printf 'ok   %s\n' "a CLI with no listing command says how instead"
  PASS=$((PASS + 1))
else
  printf 'FAIL a CLI with no listing command says how instead\n'
  head -3 "$mod_home/vibe.json" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# A worker that is not installed is not probed at all, and says which command it
# would have run.
mkdir -p "$mod_home/cfg2/handoff"
printf '{"workers":{"opencode":{"command":"handoff-no-such-cli"}}}\n' \
  >"$mod_home/cfg2/handoff/config.json"
if env XDG_CONFIG_HOME="$mod_home/cfg2" XDG_CACHE_HOME="$mod_home/cache2" \
  PATH="$FAKE_BIN:/usr/bin:/bin" HANDOFF_MODELS_TIMEOUT=10 \
  "$HANDOFF" models --json --worker opencode >"$mod_home/missing.json" 2>&1 &&
  jq -e '.workers[0].installed == false and .workers[0].source == "unavailable"
    and (.workers[0].reason | test("handoff-no-such-cli is not on PATH"))' \
    "$mod_home/missing.json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "models does not probe a CLI that is not installed"
  PASS=$((PASS + 1))
else
  printf 'FAIL models does not probe a CLI that is not installed\n'
  FAIL=$((FAIL + 1))
fi

set +e
env $(mod_env) "$HANDOFF" models --worker nope >"$mod_home/nope.txt" 2>&1
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF 'no adapter for nope' "$mod_home/nope.txt"; then
  printf 'ok   %s\n' "models refuses a worker that has no adapter"
  PASS=$((PASS + 1))
else
  printf 'FAIL models refuses a worker that has no adapter: exit %s\n' "$rc"
  FAIL=$((FAIL + 1))
fi
