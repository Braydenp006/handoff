# Task: two free days, and a most
Scope: fees.py
Category: bugfix
Read only: fees.py, tests/test_fees.py
Do not touch: anything outside Scope. Do not commit.

The first 2 days late are free, and stay free: 3 days late costs one day, 25 cents. A fee is
never more than 1000. Add `GRACE = 2` and `MOST = 1000`.

Acceptance: `python3 -m unittest tests.test_fees`
Report: files changed, tests run, uncertainties.
