#!/usr/bin/env bash
# Passes when duplicates() is correct and handles 150k values in seconds.
# Run with the fixture repo as the working directory.
set -u

set +e
output="$(timeout 12 python3 - <<'PY' 2>&1
import random
import sys
import time

from dedupe import duplicates


def reference(values):
    out = []
    for i, value in enumerate(values):
        if value in values[:i] and value not in out:
            out.append(value)
    return out


cases = [
    [],
    [1],
    [1, 1],
    [3, 1, 3, 2, 1],
    ["a", "b", "a", "c", "b", "a"],
]
for case in cases:
    got = duplicates(case)
    want = reference(case)
    if got != want:
        print("duplicates(%r) = %r, want %r" % (case, got, want), file=sys.stderr)
        sys.exit(1)

random.seed(7)
case = [random.randrange(300) for _ in range(2000)]
got = duplicates(case)
want = reference(case)
if got != want:
    print("duplicates() is wrong on the random case", file=sys.stderr)
    sys.exit(1)

values = [i % 50000 for i in range(150000)]
started = time.monotonic()
got = duplicates(values)
elapsed = time.monotonic() - started
want = list(range(50000))
if got != want:
    print("duplicates() returned the wrong 150k result", file=sys.stderr)
    sys.exit(1)
if elapsed > 5.0:
    print("duplicates() took %.2fs for 150k values; expected under 5s" % elapsed, file=sys.stderr)
    sys.exit(1)
PY
)"
rc=$?
set -e
if [[ $rc -eq 124 ]]; then
  echo "duplicates() did not finish 150k values within 12 seconds" >&2
  exit 1
fi
if [[ $rc -ne 0 ]]; then
  printf '%s\n' "$output" >&2
  exit 1
fi
