# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

mark_case() {
  local name="$1"
  shift
  if "$@"; then
    printf 'ok   %s\n' "$name"
    PASS=$((PASS + 1))
  else
    printf 'FAIL %s\n' "$name"
    FAIL=$((FAIL + 1))
  fi
}

test_mark_records_1() {
  local dir out
  dir="$(new_repo)"
  mkdir -p "$dir/.handoff"
  cat >"$dir/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,acceptance
2026-12-02T10:00:00Z,handoff/x,claude:sonnet,PASS
CSV
  out="$(cd "$dir" && "$HANDOFF" mark handoff/x fixed "two bugs, one, at review" 2>&1)"
  local rc=$?
  if [[ $rc -ne 0 ]] || [[ "$out" != "marked handoff/x: fixed" ]]; then
    printf 'FAIL mark records a verdict: exit %s, output: %s\n' "$rc" "$out"
    FAIL=$((FAIL + 1))
    return
  fi
  local last
  last="$(tail -n 1 "$dir/.handoff/marks.csv")"
  if ! grep -q ',handoff/x,fixed,two bugs; one; at review$' "$dir/.handoff/marks.csv"; then
    printf 'FAIL mark records a verdict: last row: %s\n' "$last"
    FAIL=$((FAIL + 1))
    return
  fi
  printf 'ok   mark records a verdict\n'
  PASS=$((PASS + 1))
}

test_mark_refuses() {
  local dir out1 rc1 out2 rc2 rows
  dir="$(new_repo)"
  mkdir -p "$dir/.handoff"
  cat >"$dir/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,acceptance
2026-12-02T10:00:00Z,handoff/x,claude:sonnet,PASS
CSV
  set +e
  out1="$(cd "$dir" && "$HANDOFF" mark handoff/nope clean 2>&1)"
  rc1=$?
  out2="$(cd "$dir" && "$HANDOFF" mark handoff/x great 2>&1)"
  rc2=$?
  set -e
  rows="$(wc -l <"$dir/.handoff/usage.csv")"
  if [[ $rc1 -ne 3 || $rc2 -ne 3 ]] \
    || [[ "$out1" != "error: no run in .handoff/usage.csv for branch: handoff/nope" ]] \
    || [[ "$out2" != "error: verdict must be clean, fixed or rejected" ]] \
    || [[ -e "$dir/.handoff/marks.csv" ]] \
    || [[ "$rows" -ne 2 ]]; then
    printf 'FAIL mark refuses an unknown branch or verdict: rc %s/%s, out %s / %s, rows %s\n' \
      "$rc1" "$rc2" "$out1" "$out2" "$rows"
    FAIL=$((FAIL + 1))
    return
  fi
  printf 'ok   mark refuses an unknown branch or verdict\n'
  PASS=$((PASS + 1))
}

test_mark_list() {
  local dir out n verdict
  dir="$(new_repo)"
  mkdir -p "$dir/.handoff"
  cat >"$dir/.handoff/usage.csv" <<'CSV'
timestamp,branch,model,acceptance
2026-12-02T10:00:00Z,handoff/x,claude:sonnet,PASS
CSV
  (cd "$dir" && "$HANDOFF" mark handoff/x fixed >/dev/null 2>&1)
  (cd "$dir" && "$HANDOFF" mark handoff/x clean >/dev/null 2>&1)
  out="$(cd "$dir" && "$HANDOFF" mark --list --json 2>&1)"
  n="$(printf '%s' "$out" | jq '.marks | length')"
  verdict="$(printf '%s' "$out" | jq -r '.marks[0].verdict')"
  if [[ "$n" != 1 || "$verdict" != clean ]]; then
    printf 'FAIL mark --list shows the newest verdict: %s\n' "$out"
    FAIL=$((FAIL + 1))
    return
  fi
  printf 'ok   mark --list shows the newest verdict\n'
  PASS=$((PASS + 1))
}

test_mark_records_1
test_mark_refuses
test_mark_list
