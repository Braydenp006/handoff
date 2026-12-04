# Task: make duplicate detection linear

Category: performance

Scope: dedupe.py

Read only: dedupe.py

Do not touch: anything else.

`dedupe.duplicates(values)` returns each value that occurs more than once,
once, in the order its second occurrence appears. It is correct but scans every
earlier element for every element, so it is quadratic and cannot handle real
batches. `python3` with 150,000 short values must finish in a few seconds.

Rewrite `duplicates` so it is O(n) expected time for hashable values, keeps the
same output order and still returns a new list. Use only the standard library.
The input can contain ints or strings (hashable); do not mutate it.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
