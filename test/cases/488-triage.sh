# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- handoff triage sends a failing test's log to one worker --------------

run_triage() {
  local dir="$1"
  shift
  set +e
  (cd "$dir" && FAKE_MODE=findings PATH="$FAKE_BIN:$PATH" \
    "$HANDOFF" triage "$@" >"$dir/out.txt" 2>"$dir/err.txt")
  rc=$?
  set -e
}

triage_log() { # $1 content -> path of a temp log
  local log
  log="$(mktemp)"
  TMPDIRS+=("$log")
  printf '%s\n' "$1" >"$log"
  printf '%s\n' "$log"
}

# The files the log's last lines name are the brief's reading list, and the log
# itself is in the brief. --dry-run writes it and runs nothing.
dir="$(new_repo)"
log="$(triage_log 'suite started
FAIL test/cases/999-x.sh
see hello.txt:1 for the greeting')"
run_triage "$dir" "$log" --worker agy --dry-run
brief="$(sed -n 's/^brief:  //p' "$dir/out.txt")"
if [[ "$rc" -eq 0 ]] && grep -qxF 'worker: agy' "$dir/out.txt" &&
  grep -qxF 'Read only: hello.txt' "$dir/$brief" &&
  grep -qF 'see hello.txt:1 for the greeting' "$dir/$brief"; then
  printf 'ok   %s\n' "triage writes the brief"
  PASS=$((PASS + 1))
else
  printf 'FAIL triage writes the brief: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# Only the tail of a log is triaged: the failure is at its end.
dir="$(new_repo)"
log="$(mktemp)"
TMPDIRS+=("$log")
seq -f 'L%04g noise' 1 200 >"$log"
run_triage "$dir" "$log" --worker agy --dry-run
brief="$(sed -n 's/^brief:  //p' "$dir/out.txt")"
if [[ "$rc" -eq 0 ]] && ! grep -qF 'L0001 noise' "$dir/$brief" &&
  grep -qF 'L0121 noise' "$dir/$brief" && grep -qF 'L0200 noise' "$dir/$brief"; then
  printf 'ok   %s\n' "triage keeps the last 80 lines"
  PASS=$((PASS + 1))
else
  printf 'FAIL triage keeps the last 80 lines: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# A real run hands the log to the default worker and prints its cause and fix.
dir="$(new_repo)"
log="$(triage_log 'AssertionError: 1 != 2
at hello.txt:1')"
run_triage "$dir" "$log"
if [[ "$rc" -eq 0 ]] && grep -qE '^triage  agy  ' "$dir/out.txt" &&
  grep -qE '^cause   hello\.txt:[0-9]+  ' "$dir/out.txt" &&
  grep -qE '^fix     ' "$dir/out.txt"; then
  printf 'ok   %s\n' "triage runs one worker"
  PASS=$((PASS + 1))
else
  printf 'FAIL triage runs one worker: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# No log, a log that is not there, and an empty one are each refused.
dir="$(new_repo)"
run_triage "$dir"
if [[ "$rc" -eq 3 ]] && grep -qF 'triage needs a log' "$dir/err.txt"; then
  printf 'ok   %s\n' "triage needs an argument"
  PASS=$((PASS + 1))
else
  printf 'FAIL triage needs an argument: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

dir="$(new_repo)"
run_triage "$dir" "$dir/missing.log"
if [[ "$rc" -eq 3 ]] && grep -qF 'triage needs a log' "$dir/err.txt"; then
  printf 'ok   %s\n' "triage refuses a missing log"
  PASS=$((PASS + 1))
else
  printf 'FAIL triage refuses a missing log: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

dir="$(new_repo)"
set +e
(cd "$dir" && FAKE_MODE=findings PATH="$FAKE_BIN:$PATH" \
  "$HANDOFF" triage - </dev/null >"$dir/out.txt" 2>"$dir/err.txt")
rc=$?
set -e
if [[ "$rc" -eq 3 ]] && grep -qF 'the log is empty' "$dir/err.txt"; then
  printf 'ok   %s\n' "triage refuses an empty log"
  PASS=$((PASS + 1))
else
  printf 'FAIL triage refuses an empty log: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi
