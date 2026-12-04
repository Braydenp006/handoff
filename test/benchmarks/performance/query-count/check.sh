#!/usr/bin/env bash
# Passes when summarize is O(1) queries instead of two per order.
# Run with the fixture repo as the working directory.
set -u

if ! python3 - <<'PY'
import sqlite3
import sys

import report

problems = []

def fail(message):
    problems.append(message)

conn = sqlite3.connect(":memory:")
conn.executescript(
    """
    CREATE TABLE customers (
      id INTEGER PRIMARY KEY,
      name TEXT NOT NULL
    );
    CREATE TABLE orders (
      id INTEGER PRIMARY KEY,
      customer_id INTEGER NOT NULL,
      total_cents INTEGER NOT NULL
    );
    """
)
conn.executemany(
    "INSERT INTO customers (id, name) VALUES (?, ?)",
    [(i, "Customer %03d" % i) for i in range(1, 101)],
)
conn.executemany(
    "INSERT INTO orders (id, customer_id, total_cents) VALUES (?, ?, ?)",
    [(i, (i % 100) + 1, i * 100) for i in range(1, 401)],
)
conn.commit()

statements = []
conn.set_trace_callback(statements.append)


def expected_rows(order_ids):
    rows = []
    for oid in order_ids:
        if 1 <= oid <= 400:
            customer_id = (oid % 100) + 1
            rows.append(
                {
                    "order_id": oid,
                    "customer": "Customer %03d" % customer_id,
                    "total_cents": oid * 100,
                }
            )
    return rows


statements.clear()
if report.summarize(conn, []) != []:
    fail("summarize([]) must return []")
if statements:
    fail("summarize([]) issued %d SQL statement(s); an empty list needs none" % len(statements))

statements.clear()
single = report.summarize(conn, [5])
if single != expected_rows([5]):
    fail("summarize([5]) returned the wrong row")
if len(statements) > 3:
    fail("summarize([5]) issued %d SQL statements, want at most 3" % len(statements))

order_ids = list(range(1, 301)) + [401, 402, 7]
statements.clear()
result = report.summarize(conn, order_ids)
if result != expected_rows(order_ids):
    fail("summarize() returned the wrong rows or order for the large batch")
if len(statements) > 3:
    fail("summarize() issued %d SQL statements for 300 ids, want at most 3" % len(statements))

if problems:
    for problem in problems:
        print(problem, file=sys.stderr)
    sys.exit(1)
PY
then
  exit 1
fi
