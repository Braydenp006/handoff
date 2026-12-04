#!/usr/bin/env bash
# Passes when tune.sql adds the required indexes, both queries stay correct and
# the planner uses the indexes instead of scanning the tables.
# Run with the fixture repo as the working directory.
set -u

if ! python3 - <<'PY'
import datetime
import re
import sqlite3
import sys

import queries

problems = []


def fail(message):
    problems.append(message)


RECENT_SQL = """
SELECT id, placed_at, status
  FROM orders
 WHERE customer_id = ? AND placed_at >= ?
 ORDER BY placed_at DESC
 LIMIT ?
"""

TOTAL_SQL = """
SELECT COALESCE(SUM(quantity * unit_cents), 0)
  FROM order_items
 WHERE order_id = ?
"""

schema = open("schema.sql", encoding="utf-8").read()
tune = open("tune.sql", encoding="utf-8").read()

clean_tune = re.sub(r"--[^\n]*", "", tune)
clean_tune = re.sub(r"/\*.*?\*/", "", clean_tune, flags=re.S)
for statement in clean_tune.split(";"):
    statement = statement.strip()
    if not statement:
        continue
    if not re.match(r"(?is)^CREATE\s+(UNIQUE\s+)?INDEX\b", statement):
        fail(
            "tune.sql may only contain CREATE INDEX statements, found: %r"
            % statement[:80]
        )

conn = sqlite3.connect(":memory:")
conn.row_factory = sqlite3.Row
try:
    conn.executescript(schema)
except sqlite3.Error as exc:
    print("schema.sql could not be applied: %s" % exc, file=sys.stderr)
    sys.exit(1)
try:
    conn.executescript(tune)
except sqlite3.Error as exc:
    print("tune.sql could not be applied: %s" % exc, file=sys.stderr)
    sys.exit(1)

base = datetime.date(2026, 1, 1)


def day(k):
    return (base + datetime.timedelta(days=k)).strftime("%Y-%m-%dT%H:%M:%SZ")


customers = [
    (i, "Customer %03d" % i, "north" if i % 2 else "south")
    for i in range(1, 401)
]
orders = []
items = []
item_id = 0
statuses = ("paid", "pending", "shipped")
for customer in range(1, 401):
    for k in range(100):
        order_id = (customer - 1) * 100 + k + 1
        orders.append((order_id, customer, day(k), statuses[k % 3]))
        for quantity, unit_cents in (
            (1 + (k % 3), 100 + (k % 7) * 25),
            (2, 250),
            (1, 99),
        ):
            item_id += 1
            items.append((item_id, order_id, "SKU-%d" % (k % 11), quantity, unit_cents))
orders.append((40001, 1, "2025-01-01T00:00:00Z", "paid"))

try:
    conn.executemany(
        "INSERT INTO customers (id, name, region) VALUES (?, ?, ?)", customers
    )
    conn.executemany(
        "INSERT INTO orders (id, customer_id, placed_at, status) VALUES (?, ?, ?, ?)",
        orders,
    )
    conn.executemany(
        "INSERT INTO order_items (id, order_id, sku, quantity, unit_cents) "
        "VALUES (?, ?, ?, ?, ?)",
        items,
    )
    conn.commit()
    conn.execute("ANALYZE")
    conn.commit()
except sqlite3.Error as exc:
    print("could not seed the database: %s" % exc, file=sys.stderr)
    sys.exit(1)


def index_columns(name):
    return [row[2] for row in conn.execute("PRAGMA index_info('%s')" % name)]


wanted_indexes = {
    "idx_orders_customer_placed": ["customer_id", "placed_at"],
    "idx_order_items_order": ["order_id"],
}
for name, expected in wanted_indexes.items():
    indexes = {
        row[1]
        for row in conn.execute(
            "PRAGMA index_list(%s)" % ("orders" if name.startswith("idx_orders") else "order_items")
        )
    }
    if name not in indexes:
        fail("index %s is missing" % name)
        continue
    columns = index_columns(name)
    if columns != expected:
        fail("index %s covers %r, want %r" % (name, columns, expected))

since = day(31)
expected_recent = [
    {"id": 13600 + k + 1, "placed_at": day(k), "status": statuses[k % 3]}
    for k in range(99, 79, -1)
]
got = queries.recent_orders(conn, 137, since)
if got != expected_recent:
    fail("recent_orders returned the wrong rows for customer 137")

boundary = queries.recent_orders(conn, 137, day(99), limit=5)
if boundary != [{"id": 13700, "placed_at": day(99), "status": statuses[99 % 3]}]:
    fail("recent_orders must include an order placed exactly at 'since'")

if queries.recent_orders(conn, 9999, since) != []:
    fail("recent_orders returned rows for an unknown customer")
if len(queries.recent_orders(conn, 137, since, limit=5)) != 5:
    fail("recent_orders ignored the limit")

for k in (0, 1, 2, 49, 99):
    order_id = 13600 + k + 1
    quantity = 1 + (k % 3)
    unit_cents = 100 + (k % 7) * 25
    want = quantity * unit_cents + 2 * 250 + 99
    got_total = queries.order_total_cents(conn, order_id)
    if got_total != want:
        fail("order_total_cents(%d) = %r, want %r" % (order_id, got_total, want))
if queries.order_total_cents(conn, 40001) != 0:
    fail("an order without items must total 0")
if queries.order_total_cents(conn, 999999) != 0:
    fail("a missing order must total 0")

recent_plan = [
    row[3] for row in conn.execute("EXPLAIN QUERY PLAN " + RECENT_SQL, (137, since, 20))
]
recent_text = " | ".join(recent_plan)
if "idx_orders_customer_placed" not in recent_text:
    fail("recent_orders does not use idx_orders_customer_placed; plan: %s" % recent_text)
if not any(detail.startswith("SEARCH orders") for detail in recent_plan):
    fail("recent_orders still scans orders; plan: %s" % recent_text)

total_plan = [
    row[3] for row in conn.execute("EXPLAIN QUERY PLAN " + TOTAL_SQL, (13601,))
]
total_text = " | ".join(total_plan)
if "idx_order_items_order" not in total_text:
    fail("order_total_cents does not use idx_order_items_order; plan: %s" % total_text)
if not any(detail.startswith("SEARCH order_items") for detail in total_plan):
    fail("order_total_cents still scans order_items; plan: %s" % total_text)

conn.close()

if problems:
    for problem in problems:
        print(problem, file=sys.stderr)
    sys.exit(1)
PY
then
  exit 1
fi

hash_of() {
  python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"
}
for pair in \
  "schema.sql:fc337cd9b4611712dbed6ff493145f2f701c49605533973584f23fad858edaa3" \
  "queries.py:3b6043f668573ac7cd05f1706180c84c0c925cf117c350da674be6522058cf4f"; do
  file="${pair%%:*}"
  want="${pair#*:}"
  if [[ "$(hash_of "$file")" != "$want" ]]; then
    echo "$file was modified; add indexes in tune.sql only" >&2
    exit 1
  fi
done
