# shellcheck shell=bash
# Sourced by test/run.sh after test/lib.sh; see share/tests.md.

# --- handoff review show, mark and stats keep the record -------------------

# A review dir written by hand: no worker runs, two run reports with findings
# that overlap on a.sh, and nothing else on disk.
record_repo() {
  local dir id rev
  dir="$(new_repo)"
  id=20240102T030405Z
  rev="$dir/.handoff/reviews/$id"
  mkdir -p "$rev/runs"
  jq -n --arg id "$id" '{id: $id, branch: "feature", workers: ["agy", "vibe"]}' \
    >"$rev/manifest.json"
  jq -n '{findings: [{file: "a.sh", line: 10, severity: "high",
                      claim: "reads one past the end", evidence: "a.sh:10"},
                     {file: "b.sh", line: 1, severity: "low",
                      claim: "unused variable", evidence: "b.sh:1"}],
          tokens: {total: 1000}}' >"$rev/runs/agy.json"
  jq -n '{findings: [{file: "a.sh", line: 12, severity: "low",
                      claim: "guard is missing", evidence: "a.sh:12"}],
          tokens: {total: 500}}' >"$rev/runs/vibe.json"
  printf '%s\n%s\n' "$dir" "$id"
}

run_record() {
  local dir="$1"
  shift
  set +e
  (cd "$dir" && "$HANDOFF" review "$@" >"$dir/out.txt" 2>"$dir/err.txt")
  rc=$?
  set -e
}

# show groups the two overlapping findings, newest review, no id needed.
mapfile -t info < <(record_repo)
dir="${info[0]}"
id="${info[1]}"
run_record "$dir" show --json
if [[ "$rc" -eq 0 ]] &&
  jq -e 'length == 2' "$dir/out.txt" >/dev/null 2>&1 &&
  jq -e '.[0].file == "a.sh" and .[0].line == 10 and .[0].agreement == 2 and
         .[0].severity == "high" and .[0].status == "open"' \
    "$dir/out.txt" >/dev/null 2>&1 &&
  [[ -f "$dir/.handoff/reviews/$id/groups.json" ]]; then
  printf 'ok   %s\n' "review show groups the findings"
  PASS=$((PASS + 1))
else
  printf 'FAIL review show groups the findings: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# mark records what each group turned out to be.
run_record "$dir" mark "$id" 1 confirmed --missed-by-claude
mark_one="$rc"
run_record "$dir" mark "$id" 2 false-positive
mark_two="$rc"
run_record "$dir" mark "$id" 9 confirmed
mark_nine="$rc"
groups="$dir/.handoff/reviews/$id/groups.json"
if [[ "$mark_one" -eq 0 && "$mark_two" -eq 0 && "$mark_nine" -eq 3 ]] &&
  jq -e '[.[] | select(.n == 1) | .status == "confirmed" and .missed_by_claude] |
         all' "$groups" >/dev/null 2>&1 &&
  jq -e '[.[] | select(.n == 2) | .status == "false-positive"] | all' \
    "$groups" >/dev/null 2>&1; then
  printf 'ok   %s\n' "review mark records the status"
  PASS=$((PASS + 1))
else
  printf 'FAIL review mark records the status: exits %s %s %s\n' \
    "$mark_one" "$mark_two" "$mark_nine"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi

# stats adds the runs' tokens up against what was confirmed.
run_record "$dir" stats --json
if [[ "$rc" -eq 0 ]] &&
  jq -e '.workers[] | select(.worker == "agy") |
         .findings == 2 and .confirmed == 1 and .false_positive == 1 and
         .precision == 0.5 and .missed_by_claude == 1 and .tokens == 1000' \
    "$dir/out.txt" >/dev/null 2>&1 &&
  jq -e '.workers[] | select(.worker == "vibe") |
         .findings == 1 and .confirmed == 1 and .precision == 1 and
         .tokens == 500 and .tokens_per_confirmed == 500' \
    "$dir/out.txt" >/dev/null 2>&1; then
  printf 'ok   %s\n' "review stats counts what each worker found"
  PASS=$((PASS + 1))
else
  printf 'FAIL review stats counts what each worker found: exit %s\n' "$rc"
  sed 's/^/    /' "$dir/out.txt" "$dir/err.txt"
  FAIL=$((FAIL + 1))
fi
