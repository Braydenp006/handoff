# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- a suite sweep keeps the grader out of the worker's sight ----------------
# The fixture's check.sh (and solution.patch beside it) used to reach the worker
# as a real path in the brief's Acceptance line. Now the fixture is copied to a
# private temp dir, the brief says only that a hidden check runs, the check
# still grades the run, and the copy is gone when the sweep ends.
hid_suites="$(mktemp -d)"
hid_tmp="$(mktemp -d)"
hid_mark="$(mktemp -d)"
TMPDIRS+=("$hid_suites" "$hid_tmp" "$hid_mark")
hid_fix="$hid_suites/data/tiny"
mkdir -p "$hid_fix/repo"
printf 'hello\n' >"$hid_fix/repo/hello.txt"
printf 'the answer\n' >"$hid_fix/solution.patch"
# The check records where it ran from, then grades: HID_VERDICT decides.
cat >"$hid_fix/check.sh" <<CHECK
cd "\$(dirname "\$0")" && pwd >"$hid_mark/ran-from"
test -f "$hid_mark/fail" && exit 1
exit 0
CHECK
printf '{"category": "data", "name": "tiny", "difficulty": "easy"}\n' >"$hid_fix/meta.json"
cat >"$hid_fix/brief.md" <<'BRIEF'
# Task: tiny
Category: data
Scope: hello.txt
Read only: hello.txt
Do not touch: nothing else
`bash {{BENCH}}/check.sh` grades this.
Acceptance: `bash {{BENCH}}/check.sh`
Report: files changed, tests run, uncertainties. Do not commit.
BRIEF

hid_sweep() { # <repo> <args file> -> exit code of the sweep
  (cd "$1" && env XDG_CONFIG_HOME="$1/.home/config" XDG_CACHE_HOME="$1/.home/cache" \
    XDG_STATE_HOME="$1/.home/state" HANDOFF_QUOTA_MODE=local \
    HANDOFF_SUITES_DIR="$hid_suites" TMPDIR="$hid_tmp" FAKE_MODE=ok \
    FAKE_ARGS_FILE="$2" PATH="$FAKE_BIN:/usr/bin:/bin" \
    "$HANDOFF" benchmark --suite data --workers agy --repeat 1 --jobs 1) \
    >"$1/out.txt" 2>&1
}

hid_check() { # <name> <condition result 0|1> <repo>
  if [[ "$2" -eq 0 ]]; then
    printf 'ok   %s\n' "$1"
    PASS=$((PASS + 1))
  else
    printf 'FAIL %s\n' "$1"
    sed 's/^/    /' <"$3/out.txt" | tail -15
    FAIL=$((FAIL + 1))
  fi
}

hid_repo="$(new_repo)"
hid_args="$hid_repo/args.txt"
set +e
hid_sweep "$hid_repo" "$hid_args"
hid_rc=$?
set -e

# What the worker was sent: no fixture path, no check.sh, no answer key.
hid_ok=1
if [[ "$hid_rc" -eq 0 && -s "$hid_args" ]] &&
  ! grep -qF "$hid_suites" "$hid_args" && ! grep -qF "check.sh" "$hid_args" &&
  ! grep -qF "solution.patch" "$hid_args" && grep -qF "hidden check" "$hid_args"; then
  hid_ok=0
fi
hid_check "the worker's prompt names no fixture path and no check.sh" "$hid_ok" "$hid_repo"

# The check still ran, from a private copy, and the copy is gone afterwards.
hid_from="$(cat "$hid_mark/ran-from" 2>/dev/null || true)"
hid_ok=1
if [[ -n "$hid_from" && "$hid_from" != "$hid_fix" && "$hid_from" == "$hid_tmp"/handoff-grader.* &&
  ! -e "$hid_from" ]] && ! compgen -G "$hid_tmp/handoff-grader.*" >/dev/null; then
  hid_ok=0
fi
hid_check "the check grades from a private copy that is removed after the sweep" "$hid_ok" "$hid_repo"

# A failing check still fails the sweep: hiding it did not stop it grading.
touch "$hid_mark/fail"
hid_repo2="$(new_repo)"
set +e
hid_sweep "$hid_repo2" "$hid_repo2/args.txt"
hid_rc=$?
set -e
hid_ok=1
[[ "$hid_rc" -ne 0 ]] && hid_ok=0
hid_check "a failing hidden check still fails the sweep" "$hid_ok" "$hid_repo2"
