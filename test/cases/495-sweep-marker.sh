# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- A live sweep marks itself: <base>/suite.running -------------------------
# The TUI and `handoff wait` tell a sweep in flight from one that ended by this
# file: written as the sweep starts, removed when it ends by any path. A killed
# sweep keeps it and the reader checks its pid, so nothing here kills anything.
smk_suites="$(mktemp -d)"
TMPDIRS+=("$smk_suites")
mkdir -p "$smk_suites/data/tiny/repo"
printf 'hello\n' >"$smk_suites/data/tiny/repo/hello.txt"
printf 'test -f hello.txt\n' >"$smk_suites/data/tiny/check.sh"
cat >"$smk_suites/data/tiny/meta.json" <<'JSON'
{"category": "data", "name": "tiny", "difficulty": "easy"}
JSON
cat >"$smk_suites/data/tiny/brief.md" <<BRIEF
# Task: tiny
Category: data
Scope: hello.txt
Read only: hello.txt
Do not touch: nothing else
Acceptance: \`bash {{BENCH}}/check.sh\`
Report: files changed, tests run, uncertainties. Do not commit.
BRIEF

smk_env() { # <repo> [VAR=value ...] — one case's own config, cache and state
  local repo="$1"
  shift
  printf '%s\n' "XDG_CONFIG_HOME=$repo/.home/config" "XDG_CACHE_HOME=$repo/.home/cache" \
    "XDG_STATE_HOME=$repo/.home/state" "HANDOFF_QUOTA_MODE=local" \
    "HANDOFF_SUITES_DIR=$smk_suites" "PATH=$FAKE_BIN:/usr/bin:/bin" "$@"
}

# A real sweep, in the background: FAKE_SLEEP holds the sample in flight long
# enough for the marker to be read while it is still there.
smk_repo="$(new_repo)"
(cd "$smk_repo" && env $(smk_env "$smk_repo" FAKE_MODE=ok FAKE_SLEEP=4) \
  "$HANDOFF" benchmark --suite data --workers agy --repeat 1 \
  >"$smk_repo/out.txt" 2>&1) &
smk_run=$!
smk_marker=""
for _ in $(seq 1 100); do
  smk_marker="$(ls -d "$smk_repo"/.home/state/handoff/suites/suite-*/suite.running \
    2>/dev/null | head -1 || true)"
  [[ -n "$smk_marker" ]] && break
  sleep 0.2
done
smk_live=0
if [[ -n "$smk_marker" ]] &&
  jq -e '.pid > 0 and .total >= 1 and .suite == "data"' "$smk_marker" \
    >/dev/null 2>&1; then
  smk_live=1
fi
smk_rc=0
wait "$smk_run" || smk_rc=$?
smk_left="$(find "$smk_repo/.home/state/handoff/suites" -name suite.running \
  2>/dev/null | head -1 || true)"
if [[ "$smk_live" -eq 1 && "$smk_rc" -eq 0 && -z "$smk_left" ]]; then
  printf 'ok   %s\n' "a live sweep writes suite.running with pid, total and suite, and removes it"
  PASS=$((PASS + 1))
else
  printf 'FAIL a live sweep writes suite.running with pid, total and suite, and removes it'
  printf ' (live %s, exit %s, left %s)\n' "$smk_live" "$smk_rc" "${smk_left:-none}"
  sed 's/^/    /' <"$smk_repo/out.txt" | head -20
  FAIL=$((FAIL + 1))
fi

# --dry-run spends nothing and marks nothing: it makes no state at all.
smk_dry="$(new_repo)"
set +e
(cd "$smk_dry" && env $(smk_env "$smk_dry" FAKE_MODE=ok) "$HANDOFF" \
  benchmark --suite data --workers agy --repeat 1 --dry-run \
  >"$smk_dry/out.txt" 2>&1)
smk_rc=$?
set -e
if [[ "$smk_rc" -eq 0 && ! -e "$smk_dry/.home/state/handoff/suites" ]] &&
  grep -q 'data/tiny' "$smk_dry/out.txt"; then
  printf 'ok   %s\n' "benchmark --suite --dry-run creates no suite directory and so no marker"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark --suite --dry-run creates no suite directory and so no marker: exit %s\n' \
    "$smk_rc"
  sed 's/^/    /' <"$smk_dry/out.txt" | head -20
  FAIL=$((FAIL + 1))
fi
