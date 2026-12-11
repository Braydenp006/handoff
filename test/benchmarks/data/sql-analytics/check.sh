#!/usr/bin/env bash
# Passes when minisql answers like SQLite 3.45: 8,000 statements over 80 small
# random databases (CTEs, recursive CTEs, subqueries in FROM, window functions
# with every frame kind, FILTER, ordered group_concat, printf, collations and
# NULLS FIRST/LAST on top of the plain SELECT subset), every answer recorded
# from SQLite with gen2.py beside this script and kept only when SQLite gives
# it whatever order it scans the tables in, then timed queries over
# 50,000-row tables. sqlite3 is blocked while the engine runs, and Python's
# default recursion limit is in force.
# Run with the fixture repo as the working directory.
set -u
set +e
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(pwd)"
if grep -rqE '^\s*(import|from)\s+_?sqlite3' --include='*.py' "$repo/minisql"; then
  echo "FAIL: minisql imports sqlite3, which the contract rules out"
  exit 1
fi
out1="$(timeout 900 python3 -I "$here/reference/replay.py" "$repo" "$here/reference/cases.json.gz" 2>&1)"
rc1=$?
out2="$(timeout 300 python3 -I "$here/reference/perf.py" run "$repo" "$here/reference/perf-answers.json" 2>&1)"
rc2=$?
if [[ "$rc1" -eq 0 && "$rc2" -eq 0 ]]; then
  echo "PASS: every statement matches SQLite and the timed queries are fast enough"
  exit 0
fi
echo "FAIL:"
[[ "$rc1" -eq 124 ]] && echo "  the 8,000 statements took over 15 minutes"
printf '%s\n' "$out1" | tail -40
[[ "$rc2" -eq 124 ]] && echo "  the timed queries took over 5 minutes"
printf '%s\n' "$out2" | tail -15
exit 1
