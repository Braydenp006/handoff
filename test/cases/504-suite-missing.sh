# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- benchmark --suite --missing: only the samples a pair still lacks ---------
# A suite sweep keeps its usage rows inside the sandbox it makes under
# XDG_STATE_HOME, so `--missing` can ask what agy:m1 is still short of and run
# exactly that many samples per fixture — nothing more, nothing at all when the
# pair is complete.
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
sui_have() { # <state> <category-name> — usage rows for agy:m1 in every sandbox
  local state="$1" fx="$2" f n=0 c
  for f in "$state"/*/"$fx"/.handoff/usage.csv; do
    [[ -f "$f" ]] || continue
    c="$(awk -F, 'NR > 1 && $3 == "agy:m1" { n++ } END { print n + 0 }' "$f")"
    n=$((n + c))
  done
  printf '%s\n' "$n"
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

# One earlier sweep left two samples of data/tiny and none of shell/tiny.
sui_repo1="$(new_repo)"
sui_state1="$sui_repo1/.home/state/handoff/suites"
mkdir -p "$sui_state1/old/data-tiny/.handoff"
{
  printf 'ts,cwd,model,exit\n'
  printf '2026-01-01T00:00:00Z,/tmp/r,agy:m1,0\n'
  printf '2026-01-01T00:00:01Z,/tmp/r,agy:m1,0\n'
} >"$sui_state1/old/data-tiny/.handoff/usage.csv"

# --dry-run: both fixtures stay — data/tiny needs 1, shell/tiny needs 3 — and
# runs is the sum of the needs, not fixtures × repeat.
set +e
sui_run "$sui_repo1" "$sui_suites" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite all --missing --workers agy --models m1 --dry-run --json \
  >"$sui_repo1/dry.json" 2>&1
sui_rc=$?
set -e
sui_want='["data/tiny","shell/tiny"]'
sui_got="$(jq -c '.benchmarks' <"$sui_repo1/dry.json" 2>/dev/null)"
sui_runs="$(jq -r '.runs' <"$sui_repo1/dry.json" 2>/dev/null)"
if [[ "$sui_rc" -eq 0 && "$sui_got" == "$sui_want" && "$sui_runs" == 4 ]]; then
  printf 'ok   %s\n' "benchmark --suite --missing --dry-run lists both fixtures and 4 runs"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark --suite --missing --dry-run lists both fixtures and 4 runs: exit %s\n' \
    "$sui_rc"
  sed 's/^/    /' <"$sui_repo1/dry.json" | head -10
  FAIL=$((FAIL + 1))
fi

# A real run adds exactly the missing samples: data/tiny 2 + 1, shell/tiny 0 + 3.
set +e
sui_run "$sui_repo1" "$sui_suites" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite all --missing --workers agy --models m1 \
  >"$sui_repo1/out.txt" 2>&1
sui_rc=$?
set -e
sui_data="$(sui_have "$sui_state1" data-tiny)"
sui_shell="$(sui_have "$sui_state1" shell-tiny)"
if [[ "$sui_rc" -eq 0 && "$sui_data" == 3 && "$sui_shell" == 3 ]]; then
  printf 'ok   %s\n' "benchmark --suite --missing runs only the missing samples"
  PASS=$((PASS + 1))
else
  printf 'FAIL benchmark --suite --missing runs only the missing samples: exit %s, data %s, shell %s\n' \
    "$sui_rc" "$sui_data" "$sui_shell"
  sed 's/^/    /' <"$sui_repo1/out.txt" | head -20
  FAIL=$((FAIL + 1))
fi

# Complete pair: nothing is left, so the sweep says so, exits 0 and makes no
# new sandbox.
sui_dirs_before="$(find "$sui_state1" -mindepth 1 -maxdepth 1 -name 'suite-*' \
  2>/dev/null | wc -l | tr -d ' ')"
set +e
sui_run "$sui_repo1" "$sui_suites" FAKE_MODE=ok "$HANDOFF" \
  benchmark --suite all --missing --workers agy --models m1 \
  >"$sui_repo1/again.txt" 2>&1
sui_rc=$?
set -e
sui_dirs_after="$(find "$sui_state1" -mindepth 1 -maxdepth 1 -name 'suite-*' \
  2>/dev/null | wc -l | tr -d ' ')"
if [[ "$sui_rc" -eq 0 ]] &&
  grep -qxF 'nothing missing for agy:m1' "$sui_repo1/again.txt" &&
  [[ "$sui_dirs_after" == "$sui_dirs_before" ]]; then
  printf 'ok   %s\n' "a second --suite --missing says nothing is missing and spends nothing"
  PASS=$((PASS + 1))
else
  printf 'FAIL a second --suite --missing says nothing is missing and spends nothing: exit %s, %s -> %s dir(s)\n' \
    "$sui_rc" "$sui_dirs_before" "$sui_dirs_after"
  sed 's/^/    /' <"$sui_repo1/again.txt" | head -20
  FAIL=$((FAIL + 1))
fi
