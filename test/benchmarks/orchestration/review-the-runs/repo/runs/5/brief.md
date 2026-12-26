# Task: a limit for each kind of member
Scope: limits.py
Category: refactor
Read only: limits.py, tests/test_limits.py
Do not touch: anything outside Scope. Do not commit.

`MOST` becomes `{"adult": 5, "child": 3, "staff": 20}`, and `allowed` looks up `member["kind"]`,
"adult" when there is none. Everything else stays as it is.

Acceptance: `python3 -m unittest tests.test_limits`
Report: files changed, tests run, uncertainties.
