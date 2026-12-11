# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- --suite --difficulty runs only the fixtures of those difficulties -------
# Every fixture's meta.json says easy, medium, hard, harder, deadly, impossible, deadliest or opus-killer. --difficulty keeps only
# the matching ones, and every later step (totals, dry run, the sweep) sees the
# filtered list; a list that matches nothing is not an error, just nothing to do.
sd_env() { # <repo> <suites> -> the environment lines for one suite case
  printf '%s\n' "XDG_CONFIG_HOME=$1/.home/config" "XDG_CACHE_HOME=$1/.home/cache" \
    "XDG_STATE_HOME=$1/.home/state" "HANDOFF_QUOTA_MODE=local" \
    "HANDOFF_SUITES_DIR=$2" "PATH=$FAKE_BIN:/usr/bin:/bin"
}
sd_run() { # <repo> <suites> [VAR=value ...] <command...> — inside the case's own home
  local repo="$1" suites="$2"
  shift 2
  (cd "$repo" && env $(sd_env "$repo" "$suites") "$@")
}
sd_fixture() { # <suites> <category> <name> <difficulty>
  mkdir -p "$1/$2/$3/repo"
  printf 'hello\n' >"$1/$2/$3/repo/hello.txt"
  printf 'test -f hello.txt\n' >"$1/$2/$3/check.sh"
  cat >"$1/$2/$3/meta.json" <<JSON
{"category": "$2", "name": "$3", "difficulty": "$4"}
JSON
  cat >"$1/$2/$3/brief.md" <<BRIEF
# Task: $3
Category: $2
Scope: hello.txt
Read only: hello.txt
Do not touch: nothing else
Acceptance: \`bash {{BENCH}}/check.sh\`
Report: files changed, tests run, uncertainties. Do not commit.
BRIEF
}

sd_suites="$(mktemp -d)"
TMPDIRS+=("$sd_suites")
sd_fixture "$sd_suites" data e1 easy
sd_fixture "$sd_suites" data m1 medium
sd_fixture "$sd_suites" data h1 hard

# --difficulty hard keeps data/h1 alone, and the dry run says which filter ran.
sd_repo1="$(new_repo)"
set +e
sd_run "$sd_repo1" "$sd_suites" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite data --workers agy --difficulty hard --dry-run \
  >"$sd_repo1/out.txt" 2>&1
sd_rc=$?
set -e
if [[ "$sd_rc" -eq 0 ]] &&
  grep -q 'data/h1' "$sd_repo1/out.txt" &&
  ! grep -q 'data/e1' "$sd_repo1/out.txt" &&
  ! grep -q 'data/m1' "$sd_repo1/out.txt" &&
  grep -q '1 benchmark(s)' "$sd_repo1/out.txt" &&
  grep -q 'difficulty: hard' "$sd_repo1/out.txt"; then
  printf 'ok   %s\n' "benchmark --suite data --difficulty hard dry-runs data/h1 only"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark --suite data --difficulty hard dry-runs data/h1 only: exit %s\n' "$sd_rc"
  sed 's/^/    /' <"$sd_repo1/out.txt" | head -20
  FAIL=$((FAIL + 1))
fi

# A list keeps both of its difficulties and drops the third.
sd_repo2="$(new_repo)"
set +e
sd_run "$sd_repo2" "$sd_suites" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite data --workers agy --difficulty easy,medium --dry-run \
  >"$sd_repo2/out.txt" 2>&1
sd_rc=$?
set -e
if [[ "$sd_rc" -eq 0 ]] &&
  grep -q 'data/e1' "$sd_repo2/out.txt" &&
  grep -q 'data/m1' "$sd_repo2/out.txt" &&
  ! grep -q 'data/h1' "$sd_repo2/out.txt" &&
  grep -q '2 benchmark(s)' "$sd_repo2/out.txt"; then
  printf 'ok   %s\n' "benchmark --suite data --difficulty easy,medium keeps e1 and m1"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark --suite data --difficulty easy,medium keeps e1 and m1: exit %s\n' "$sd_rc"
  sed 's/^/    /' <"$sd_repo2/out.txt" | head -20
  FAIL=$((FAIL + 1))
fi

# No --difficulty means every fixture, and no difficulty line at all.
sd_repo3="$(new_repo)"
set +e
sd_run "$sd_repo3" "$sd_suites" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite data --workers agy --dry-run \
  >"$sd_repo3/out.txt" 2>&1
sd_rc=$?
set -e
if [[ "$sd_rc" -eq 0 ]] &&
  grep -q 'data/e1' "$sd_repo3/out.txt" &&
  grep -q 'data/m1' "$sd_repo3/out.txt" &&
  grep -q 'data/h1' "$sd_repo3/out.txt" &&
  grep -q '3 benchmark(s)' "$sd_repo3/out.txt" &&
  ! grep -q 'difficulty:' "$sd_repo3/out.txt"; then
  printf 'ok   %s\n' "benchmark --suite data without --difficulty runs all three"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark --suite data without --difficulty runs all three: exit %s\n' "$sd_rc"
  sed 's/^/    /' <"$sd_repo3/out.txt" | head -20
  FAIL=$((FAIL + 1))
fi

# A difficulty that matches nothing is not an error: nothing runs, and the
# message names both the difficulty and the category that has none.
sd_shell="$(mktemp -d)"
TMPDIRS+=("$sd_shell")
sd_fixture "$sd_shell" shell only easy
sd_repo4="$(new_repo)"
set +e
sd_run "$sd_repo4" "$sd_shell" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite shell --workers agy --difficulty hard --dry-run \
  >"$sd_repo4/out.txt" 2>&1
sd_rc=$?
set -e
if [[ "$sd_rc" -eq 0 ]] && grep -q 'no hard benchmarks in shell' "$sd_repo4/out.txt" &&
  ! grep -q 'shell/only' "$sd_repo4/out.txt"; then
  printf 'ok   %s\n' "benchmark --suite shell --difficulty hard says no hard benchmarks in shell"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark --suite shell --difficulty hard says no hard benchmarks in shell: exit %s\n' "$sd_rc"
  sed 's/^/    /' <"$sd_repo4/out.txt" | head -20
  FAIL=$((FAIL + 1))
fi

# An unknown difficulty is refused before anything is read or spent.
sd_repo5="$(new_repo)"
set +e
sd_run "$sd_repo5" "$sd_suites" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite data --workers agy --difficulty extreme --dry-run \
  >"$sd_repo5/out.txt" 2>&1
sd_rc=$?
set -e
if [[ "$sd_rc" -eq 3 ]] &&
  grep -q 'error: --difficulty takes easy, medium, hard, harder, deadly, impossible, deadliest or opus-killer' "$sd_repo5/out.txt"; then
  printf 'ok   %s\n' "benchmark --difficulty extreme exits 3 with the message on stderr"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark --difficulty extreme exits 3 with the message on stderr: exit %s\n' "$sd_rc"
  sed 's/^/    /' <"$sd_repo5/out.txt" | head -10
  FAIL=$((FAIL + 1))
fi
