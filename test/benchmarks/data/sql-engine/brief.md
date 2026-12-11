# Task: make minisql answer exactly like SQLite

Category: data

Scope: minisql/lexer.py, minisql/parser.py, minisql/values.py, minisql/db.py

Read only: README.md, minisql/__init__.py, minisql/errors.py, tests/test_basic.py

Where to look: tokens and grammar in lexer.py and parser.py, type affinity,
conversions and comparison in values.py, joins, grouping, aggregates,
compounds, ordering and subqueries in db.py.

Do not touch: minisql/__init__.py, minisql/errors.py, README.md.

minisql is a weekend prototype: one table per query, Python comparisons and
arithmetic, four functions, no joins, grouping, subqueries or compounds.
README.md is the contract. Every statement in its subset must return exactly
what SQLite 3.45 returns (same rows, same Python type and value in each
cell), or raise SqlError where SQLite raises an error, and it is checked on
thousands of random statements over random tables.
- Column and expression affinity, comparisons, conversions, overflow, NULL
  handling, aggregates, compounds, ORDER BY and LIMIT exactly as SQLite.
- Joins, IN (select), uncorrelated subqueries, GROUP BY, DISTINCT and ORDER
  BY over 50,000-row tables in a few seconds each.
- The engine must not import sqlite3; your own tests may use it freely.
Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
