# Task: make minisql answer exactly like SQLite, windows and CTEs included

Category: data

Scope: minisql/lexer.py, minisql/parser.py, minisql/values.py, minisql/db.py

Read only: README.md, minisql/__init__.py, minisql/errors.py, tests/test_basic.py

Where to look: tokens and grammar in lexer.py and parser.py, type affinity,
conversions, collations and comparison in values.py, joins, grouping,
aggregates, windows, CTEs, compounds, ordering and subqueries in db.py.

Do not touch: minisql/__init__.py, minisql/errors.py, README.md.

minisql is a weekend prototype: one table per query, Python comparisons and
arithmetic, four functions, no joins, grouping, subqueries, windows or CTEs.
README.md is the contract. Every statement in its subset must return exactly
what SQLite 3.45 returns (same rows, same Python type and value in each
cell), or raise SqlError where SQLite raises an error, and it is checked on
thousands of random statements over random tables.
- Affinity, comparisons, collations, conversions, overflow, NULL handling,
  printf, aggregates with FILTER and ORDER BY, compounds, ORDER BY with
  NULLS FIRST/LAST and LIMIT exactly as SQLite.
- CTEs (recursive too), subqueries in FROM, and window functions with every
  frame kind, EXCLUDE and named windows, exactly as SQLite.
- Joins, windows, recursive CTEs, GROUP BY and ORDER BY over 50,000-row
  tables in a few seconds each. The engine must not import sqlite3.
Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
