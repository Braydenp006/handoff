# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- Batch: --suite --jobs N runs several fixture sweeps concurrently --------
# With --jobs N up to N fixture sweeps run at once, each in its own subshell;
# nothing prints until they are all done, then the fixtures are reported in
# glob order. --jobs 1 behaves exactly as before.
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
for sui_cat in data shell; do
  mkdir -p "$sui_suites/$sui_cat/tiny/repo"
  printf 'hello\n' >"$sui_suites/$sui_cat/tiny/repo/hello.txt"
  printf 'test -f hello.txt\n' >"$sui_suites/$sui_cat/tiny/check.sh"
  cat >"$sui_suites/$sui_cat/tiny/meta.json" <<JSON
{"category": "$sui_cat", "name": "tiny", "difficulty": "easy"}
JSON
  cat >"$sui_suites/$sui_cat/tiny/brief.md" <<BRIEF
# Task: tiny
Category: $sui_cat
Scope: hello.txt
Read only: hello.txt
Do not touch: nothing else
Acceptance: \`bash {{BENCH}}/check.sh\`
Report: files changed, tests run, uncertainties. Do not commit.
BRIEF
done

# --jobs 1 is today's behavior: every fixture reported, data/tiny before
# shell/tiny (the glob order), exit 0.
sui_repo1="$(new_repo)"
set +e
sui_run "$sui_repo1" "$sui_suites" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite all --workers agy --repeat 1 --jobs 1 \
  >"$sui_repo1/out.txt" 2>&1
sui_rc=$?
set -e
if [[ "$sui_rc" -eq 0 ]] &&
  [[ "$(grep -m1 -E '^(data|shell)/tiny$' "$sui_repo1/out.txt")" == 'data/tiny' ]] &&
  [[ "$(grep -cE '^(data|shell)/tiny$' "$sui_repo1/out.txt")" -eq 2 ]]; then
  printf 'ok   %s\n' "benchmark --suite all --jobs 1 reports both fixtures in glob order"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark --suite all --jobs 1 reports both fixtures in glob order: exit %s\n' "$sui_rc"
  sed 's/^/    /' <"$sui_repo1/out.txt" | head -20
  FAIL=$((FAIL + 1))
fi

# --jobs 2 runs the sweeps concurrently: same report, and each fixture's
# throwaway repo keeps the run.log its sweep wrote.
sui_repo2="$(new_repo)"
set +e
sui_run "$sui_repo2" "$sui_suites" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite all --workers agy --repeat 1 --jobs 2 \
  >"$sui_repo2/out.txt" 2>&1
sui_rc=$?
set -e
sui_state="$sui_repo2/.home/state/handoff/suites"
if [[ "$sui_rc" -eq 0 ]] &&
  [[ "$(grep -m1 -E '^(data|shell)/tiny$' "$sui_repo2/out.txt")" == 'data/tiny' ]] &&
  [[ "$(grep -cE '^(data|shell)/tiny$' "$sui_repo2/out.txt")" -eq 2 ]] &&
  [[ "$(find "$sui_state" -name run.log 2>/dev/null | wc -l | tr -d ' ')" -eq 2 ]]; then
  printf 'ok   %s\n' "benchmark --suite all --jobs 2 runs both sweeps and keeps their run.log"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark --suite all --jobs 2 runs both sweeps and keeps their run.log: exit %s\n' "$sui_rc"
  sed 's/^/    /' <"$sui_repo2/out.txt" | head -20
  FAIL=$((FAIL + 1))
fi

# --jobs outside 1..8 is refused.
sui_repo3="$(new_repo)"
set +e
sui_run "$sui_repo3" "$sui_suites" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite all --workers agy --repeat 1 --jobs 0 \
  >"$sui_repo3/out.txt" 2>&1
sui_rc=$?
set -e
if [[ "$sui_rc" -eq 3 ]] &&
  grep -q 'error: --jobs takes a whole number 1..8' "$sui_repo3/out.txt"; then
  printf 'ok   %s\n' "benchmark --suite --jobs 0 exits 3 with the message on stderr"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark --suite --jobs 0 exits 3 with the message on stderr: exit %s\n' "$sui_rc"
  sed 's/^/    /' <"$sui_repo3/out.txt" | head -10
  FAIL=$((FAIL + 1))
fi

# --dry-run --jobs N prints the jobs line and still spends nothing.
sui_repo4="$(new_repo)"
set +e
sui_run "$sui_repo4" "$sui_suites" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite all --workers agy --repeat 1 --jobs 3 --dry-run \
  >"$sui_repo4/out.txt" 2>&1
sui_rc=$?
set -e
if [[ "$sui_rc" -eq 0 ]] && grep -q '^  jobs: 3$' "$sui_repo4/out.txt" &&
  [[ ! -e "$sui_repo4/.home/state/handoff/suites" ]]; then
  printf 'ok   %s\n' "benchmark --suite --dry-run --jobs 3 prints jobs: 3 and creates nothing"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark --suite --dry-run --jobs 3 prints jobs: 3 and creates nothing: exit %s\n' "$sui_rc"
  sed 's/^/    /' <"$sui_repo4/out.txt" | head -20
  FAIL=$((FAIL + 1))
fi

# A sample that fails acceptance must still fail the suite under --jobs > 1:
# its sweep dies inside its own subshell, and a lost exit code is not a pass.
sui_fail_suites="$(mktemp -d)"
TMPDIRS+=("$sui_fail_suites")
mkdir -p "$sui_fail_suites/shell/broken/repo"
printf 'hello\n' >"$sui_fail_suites/shell/broken/repo/hello.txt"
printf 'exit 1\n' >"$sui_fail_suites/shell/broken/check.sh"
printf '{"category": "shell", "name": "broken", "difficulty": "easy"}\n' \
  >"$sui_fail_suites/shell/broken/meta.json"
cat >"$sui_fail_suites/shell/broken/brief.md" <<BRIEF
# Task: broken
Category: shell
Scope: hello.txt
Read only: hello.txt
Do not touch: nothing else
Acceptance: \`bash {{BENCH}}/check.sh\`
Report: files changed, tests run, uncertainties. Do not commit.
BRIEF
sui_repo5="$(new_repo)"
set +e
sui_run "$sui_repo5" "$sui_fail_suites" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite all --workers agy --repeat 1 --jobs 2 \
  >"$sui_repo5/out.txt" 2>&1
sui_rc=$?
set -e
sui_rcfile="$(find "$sui_repo5/.home/state/handoff/suites" -name rc 2>/dev/null | head -1)"
if [[ "$sui_rc" -eq 1 ]] && grep -qE '^shell/broken$' "$sui_repo5/out.txt" &&
  [[ -f "$sui_rcfile" && "$(<"$sui_rcfile")" == 1 ]]; then
  printf 'ok   %s\n' "benchmark --suite --jobs 2 keeps a failing sample's exit code"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark --suite --jobs 2 keeps a failing sample'"'"'s exit code: exit %s\n' "$sui_rc"
  sed 's/^/    /' <"$sui_repo5/out.txt" | head -20
  FAIL=$((FAIL + 1))
fi

# Two core processes can start in the same second — that is what the TUI's one
# process per marked pair does — and a second-granularity suite id handed both
# the same state directory, so their fixture copies and `git init`s raced and
# both suites were corrupt ("cannot copy ... pre-push.sample", exit 128). The id
# carries the pid now, so each run keeps its own directory and its own results.
sui_repo6="$(new_repo)"
sui_state6="$sui_repo6/.home/state/handoff/suites"
set +e
sui_run "$sui_repo6" "$sui_suites" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite data --workers agy --repeat 1 >"$sui_repo6/a.txt" 2>&1 &
sui_pid_a=$!
sui_run "$sui_repo6" "$sui_suites" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite data --workers agy --repeat 1 >"$sui_repo6/b.txt" 2>&1 &
sui_pid_b=$!
wait "$sui_pid_a"
sui_rc_a=$?
wait "$sui_pid_b"
sui_rc_b=$?
set -e
sui_dirs6="$(find "$sui_state6" -mindepth 1 -maxdepth 1 -name 'suite-*' 2>/dev/null \
  | wc -l | tr -d ' ')"
if [[ "$sui_rc_a" -eq 0 && "$sui_rc_b" -eq 0 && "$sui_dirs6" == 2 ]] &&
  grep -qF 'data/tiny' "$sui_repo6/a.txt" &&
  grep -qF 'data/tiny' "$sui_repo6/b.txt"; then
  printf 'ok   %s\n' "two suites started in the same second keep their own state"
  PASS=$((PASS + 1))
else
  printf 'FAIL two suites started in the same second keep their own state: exits %s/%s, %s dir(s)\n' \
    "$sui_rc_a" "$sui_rc_b" "$sui_dirs6"
  sed 's/^/    a: /' <"$sui_repo6/a.txt" | head -8
  sed 's/^/    b: /' <"$sui_repo6/b.txt" | head -8
  FAIL=$((FAIL + 1))
fi
