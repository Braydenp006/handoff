# Task: write tests that pin the duration parser

Category: tests

Scope: test_parse_duration.py

Read only: parse_duration.py

Do not touch: parse_duration.py.

`parse_duration.parse_duration(s)` turns a short duration string into seconds:
`"45s"` is 45, `"2h"` is 7200, `"1h30m"` is 5400, `"2m30s"` is 150. Malformed
input raises `ValueError`, for example `""`, `"5x"` and `"h"`. The repository
has no tests. Write `test_parse_duration.py`, a `unittest` module that pins
this behaviour: at least four test methods, run with `python3 -m unittest -q
test_parse_duration`. Do not change `parse_duration.py`; the tests must fail
if its behaviour changes, so assert on real values and on the errors.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
