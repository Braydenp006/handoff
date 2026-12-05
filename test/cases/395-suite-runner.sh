# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: --suite runs the shipped benchmarks in throwaway repos -----------
# A suite is a directory of fixtures, one per category, each with a repo/, a
# check.sh, a meta.json and a brief.md whose {{BENCH}} names the fixture's own
# absolute path. `benchmark suites` indexes them; `--suite` copies each fixture
# into its own throwaway repo and runs the ordinary benchmark engine there.
sui_env() { # <repo> <suites> -> the environment lines for one suite case
  printf '%s\n' "XDG_CONFIG_HOME=$1/.home/config" "XDG_CACHE_HOME=$1/.home/cache" \
    "XDG_STATE_HOME=$1/.home/state" "HANDOFF_QUOTA_MODE=local" \
    "HANDOFF_SUITES_DIR=$2" "PATH=$FAKE_BIN:/usr/bin:/bin"
}
sui_run() { # <repo> <suites> [VAR=value ...] <command...> — inside the case's own home
  local repo="$1" suites="$2"
  shift 2
  (cd "$repo" && env $(sui_env "$repo" "$suites") "$@")
}

sui_suites="$(mktemp -d)"
TMPDIRS+=("$sui_suites")
mkdir -p "$sui_suites/data/tiny/repo"
printf 'hello\n' >"$sui_suites/data/tiny/repo/hello.txt"
printf 'test -f hello.txt\n' >"$sui_suites/data/tiny/check.sh"
cat >"$sui_suites/data/tiny/meta.json" <<'JSON'
{"category": "data", "name": "tiny", "difficulty": "easy"}
JSON
cat >"$sui_suites/data/tiny/brief.md" <<BRIEF
# Task: tiny
Category: data
Scope: hello.txt
Read only: hello.txt
Do not touch: nothing else
Acceptance: \`bash {{BENCH}}/check.sh\`
Report: files changed, tests run, uncertainties. Do not commit.
BRIEF

# `benchmark suites --json` indexes the fixtures: one sorted array row per
# benchmark, straight from each meta.json.
sui_repo1="$(new_repo)"
sui_json="$(sui_run "$sui_repo1" "$sui_suites" "$HANDOFF" benchmark suites --json 2>/dev/null)"
if jq -e 'length == 1
  and .[0] == {category: "data", name: "tiny", difficulty: "easy"}' \
  <<<"$sui_json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "benchmark suites --json lists each fixture from its meta.json"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark suites --json lists each fixture from its meta.json\n'
  printf '%s\n' "$sui_json" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# `--suite data` runs the fixture in a throwaway repo and leaves a suite.json
# behind; the sample itself is an ordinary sweep, so its manifest carries the
# brief's category.
sui_repo2="$(new_repo)"
set +e
sui_run "$sui_repo2" "$sui_suites" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite data --workers agy --repeat 1 \
  >"$sui_repo2/out.txt" 2>&1
sui_rc=$?
set -e
sui_suite_json="$(find "$sui_repo2/.home/state/handoff/suites" -name suite.json 2>/dev/null | head -1)"
sui_manifest="$(find "$sui_repo2/.home/state/handoff/suites" \
  -path '*/.handoff/benchmarks/*/manifest.json' 2>/dev/null | head -1)"
if [[ "$sui_rc" -eq 0 && -n "$sui_suite_json" && -n "$sui_manifest" ]] &&
  jq -e '.category == "data"' "$sui_manifest" >/dev/null 2>&1 &&
  grep -qx '__pycache__/' "${sui_manifest%/.handoff/benchmarks/*}/.gitignore" &&
  jq -e '.benchmarks == ["data/tiny"] and .repeat == 1' \
    "$sui_suite_json" >/dev/null 2>&1; then
  printf 'ok   %s\n' "benchmark --suite data runs the fixture in a throwaway repo"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark --suite data runs the fixture in a throwaway repo: exit %s\n' "$sui_rc"
  sed 's/^/    /' <"$sui_repo2/out.txt" | head -20
  FAIL=$((FAIL + 1))
fi

# --dry-run spends nothing: it lists the benchmarks and the run count, and
# leaves no suites dir under XDG_STATE_HOME.
sui_repo3="$(new_repo)"
set +e
sui_run "$sui_repo3" "$sui_suites" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite data --workers agy --repeat 1 --dry-run \
  >"$sui_repo3/out.txt" 2>&1
sui_rc=$?
set -e
if [[ "$sui_rc" -eq 0 && ! -e "$sui_repo3/.home/state/handoff/suites" ]] &&
  grep -q 'data/tiny' "$sui_repo3/out.txt" &&
  grep -q '1 run(s)' "$sui_repo3/out.txt" &&
  ! grep -qE '^  [a-z]+/[a-z0-9-]+\)$' "$sui_repo3/out.txt"; then
  printf 'ok   %s\n' "benchmark --suite --dry-run lists the runs and creates nothing"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark --suite --dry-run lists the runs and creates nothing: exit %s\n' "$sui_rc"
  sed 's/^/    /' <"$sui_repo3/out.txt" | head -20
  FAIL=$((FAIL + 1))
fi

# An unknown category is refused with the categories there are.
sui_repo4="$(new_repo)"
set +e
sui_run "$sui_repo4" "$sui_suites" "$HANDOFF" benchmark --suite nope \
  >"$sui_repo4/out.txt" 2>&1
sui_rc=$?
set -e
if [[ "$sui_rc" -eq 3 ]] && grep -q 'data' "$sui_repo4/out.txt"; then
  printf 'ok   %s\n' "benchmark --suite nope exits 3 and lists the categories"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark --suite nope exits 3 and lists the categories: exit %s\n' "$sui_rc"
  sed 's/^/    /' <"$sui_repo4/out.txt" | head -10
  FAIL=$((FAIL + 1))
fi
