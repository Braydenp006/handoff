#!/usr/bin/env bash
# Passes when values.json matches the bar heights in chart.png.
# Run with the fixture repo as the working directory.
set -u

if ! python3 - <<'PY'
import json
import sys

try:
    with open("values.json", encoding="utf-8") as handle:
        values = json.load(handle)
except Exception as exc:  # noqa: BLE001 - any unreadable file is a failure
    print("values.json is not readable JSON: %s" % exc, file=sys.stderr)
    sys.exit(1)

# Measured bar heights, in score units, from chart.png.
expected = {"q1": 47.0, "q2": 62.0, "q3": 88.0, "q4": 71.0}

problems = []
for key, want in expected.items():
    got = values.get(key)
    if isinstance(got, bool) or not isinstance(got, (int, float)):
        problems.append("%s is missing from values.json or is not a number" % key)
        continue
    if abs(got - want) > want * 0.05:
        problems.append("%s = %r, more than 5%% away from its bar (%r)" % (key, got, want))

if problems:
    for problem in problems:
        print(problem, file=sys.stderr)
    sys.exit(1)
PY
then
  exit 1
fi

want_sha="16528df635719d434e1e068b821dada9acff663b6eb98da70d1efff3fd76393c"
got_sha="$(sha256sum chart.png | cut -d' ' -f1)"
if [[ "$got_sha" != "$want_sha" ]]; then
  echo "chart.png was modified; read it, do not redraw it" >&2
  exit 1
fi

if [[ -e data.csv ]]; then
  echo "data.csv is still here; the old deck's numbers must not survive" >&2
  exit 1
fi
