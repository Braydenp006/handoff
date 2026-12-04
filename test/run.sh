#!/usr/bin/env bash
# Smoke tests for bin/handoff. Each case gets a fresh git repo and fake worker
# CLIs on PATH, so nothing is spent and no real worker runs.
#
#   ./test/run.sh                          every file in test/cases/, in order
#   ./test/run.sh test/cases/070-prices.sh one file: what a brief's Acceptance runs
#
# A new feature gets its own file in test/cases/ (see share/tests.md), so a
# worker reads ~100 lines instead of the whole suite.

set -euo pipefail
# shellcheck source=test/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

if [[ $# -gt 0 ]]; then CASES=("$@"); else CASES=("$ROOT"/test/cases/*.sh); fi
for case_file in "${CASES[@]}"; do
  # shellcheck source=/dev/null
  source "$case_file"
done

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
