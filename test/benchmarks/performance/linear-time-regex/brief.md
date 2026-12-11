# Task: make the regex engine exact and linear-time

Category: performance

Scope: parser.py, matcher.py, regex.py

Read only: README.md, parser.py, matcher.py, regex.py, errors.py, tests/test_regex.py

Where to look: the parser in parser.py, the backtracking matcher in matcher.py, the API in regex.py.

Do not touch: errors.py, tests/, README.md.

Our search box takes user patterns. The engine backtracks (one user pattern
froze a worker for an hour), misses half the syntax, and disagrees with Python
on details. README.md is the contract: the syntax, the errors, and the rule
that results equal Python's `re` with `re.ASCII`.
- `search` and `fullmatch` return exactly what `re` returns for every pattern
  in the syntax: greedy and lazy quantifiers, counted repeats, alternation
  order, classes, escapes, `.` and `$`.
- Everything outside the syntax raises `PatternError`, including a repeated
  expression that can match the empty string.
- Any accepted pattern searches 20,000 characters in well under a second.
- Do not use Python's `re` module (or any other regex library) in the engine.
- Keep `compile`, `search`, `fullmatch` and `PatternError` as they are.
Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
