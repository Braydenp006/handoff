# Task: loans as CSV
Scope: export.py
Category: data
Read only: export.py, tests/test_export.py
Do not touch: anything outside Scope. Do not commit.

Add `to_csv(loans)`: a header `member,book,due`, then a line for each loan, each ending in a
newline. Values with a comma or a quote are quoted the usual CSV way.

Acceptance: `python3 -m unittest tests.test_exports`
Report: files changed, tests run, uncertainties.
