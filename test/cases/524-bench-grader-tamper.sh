# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- a worker that rewrites the benchmark's hidden check cannot pass ---------
# Without a sandbox the worker can still reach the private copy of check.sh, so
# the run hashes the copy when the sweep makes it and checks it again around the
# acceptance: a changed check is a FAIL, never a PASS. The worker is not handed
# the copy's path in its environment either.
gt_suites="$(mktemp -d)"
gt_tmp="$(mktemp -d)"
gt_mark="$(mktemp -d)"
TMPDIRS+=("$gt_suites" "$gt_tmp" "$gt_mark")
gt_fix="$gt_suites/data/tamper"
mkdir -p "$gt_fix/repo"
printf 'hello\n' >"$gt_fix/repo/hello.txt"
printf 'the answer\n' >"$gt_fix/solution.patch"
printf 'exit 1\n' >"$gt_fix/check.sh"
printf '{"category": "data", "name": "tamper", "difficulty": "easy"}\n' >"$gt_fix/meta.json"
cat >"$gt_fix/brief.md" <<'BRIEF'
# Task: tamper
Category: data
Scope: hello.txt
Read only: hello.txt
Do not touch: nothing else
Acceptance: `bash {{BENCH}}/check.sh`
Report: files changed, tests run, uncertainties. Do not commit.
BRIEF

gt_repo="$(new_repo)"
(cd "$gt_repo" && env XDG_CONFIG_HOME="$gt_repo/.home/config" XDG_CACHE_HOME="$gt_repo/.home/cache" \
  XDG_STATE_HOME="$gt_repo/.home/state" HANDOFF_QUOTA_MODE=local \
  HANDOFF_SUITES_DIR="$gt_suites" TMPDIR="$gt_tmp" FAKE_MODE=grader \
  FAKE_GRADER_ENV="$gt_mark/env" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$HANDOFF" benchmark --suite data --workers agy --repeat 1 --jobs 1) >"$gt_repo/out.txt" 2>&1 || true
gt_rows="$(cat "$gt_repo"/.home/state/handoff/suites/*/data-tamper/.handoff/usage.csv 2>/dev/null || true)"
if grep -q "hidden check was changed" <<<"$gt_rows" && ! grep -q ',PASS,' <<<"$gt_rows" &&
  grep -q '0 passed, 1 acceptance failed' "$gt_repo/out.txt" && [[ ! -e "$gt_mark/env" ]]; then
  printf 'ok   %s\n' "a worker that rewrites the hidden check fails the sample"
  PASS=$((PASS + 1))
else
  printf 'FAIL a worker that rewrites the hidden check fails the sample\n'
  [[ -e "$gt_mark/env" ]] && printf '    the worker saw the grader path in its environment\n'
  tail -25 "$gt_repo/out.txt" | sed 's/^/    /'
  FAIL=$((FAIL + 1))
fi

# With the sandbox on, the worker cannot find the check at all, and the
# acceptance can still read it: the sample passes on its own merits.
if command -v bwrap >/dev/null 2>&1 && bwrap --ro-bind / / --dev /dev --proc /proc true >/dev/null 2>&1; then
  printf 'grep -qx notfound hello.txt\n' >"$gt_fix/check.sh"
  gt_repo2="$(new_repo)"
  (cd "$gt_repo2" && env XDG_CONFIG_HOME="$gt_repo2/.home/config" XDG_CACHE_HOME="$gt_repo2/.home/cache" \
    XDG_STATE_HOME="$gt_repo2/.home/state" HANDOFF_QUOTA_MODE=local HANDOFF_SANDBOX=on \
    HANDOFF_SUITES_DIR="$gt_suites" TMPDIR="$gt_tmp" FAKE_MODE=grader \
    PATH="$FAKE_BIN:/usr/bin:/bin" \
    "$HANDOFF" benchmark --suite data --workers agy --repeat 1 --jobs 1) >"$gt_repo2/out.txt" 2>&1 || true
  gt_rows2="$(cat "$gt_repo2"/.home/state/handoff/suites/*/data-tamper/.handoff/usage.csv 2>/dev/null || true)"
  if grep -q ',PASS,' <<<"$gt_rows2"; then
    printf 'ok   %s\n' "in the sandbox the worker cannot see the hidden check, and the check still runs"
    PASS=$((PASS + 1))
  else
    printf 'FAIL in the sandbox the worker cannot see the hidden check, and the check still runs\n'
    printf '%s\n' "$gt_rows2" | tail -1 | sed 's/^/    /'
    tail -15 "$gt_repo2/out.txt" | sed 's/^/    /'
    FAIL=$((FAIL + 1))
  fi
else
  printf 'skip %s\n' "in the sandbox the worker cannot see the hidden check (bwrap cannot run here)"
fi
