# Task: renew a loan
Scope: loans.py
Category: api
Read only: loans.py, tests/test_loans.py
Do not touch: anything outside Scope. Do not commit.

Add `renew(loan, day)`: a copy of the loan, due `LENGTH` days after the day it was due, with
`renewed` one higher. `ValueError` when it is late or was renewed twice already.

Acceptance: `python3 -m unittest tests.test_loans`
Report: files changed, tests run, uncertainties.
