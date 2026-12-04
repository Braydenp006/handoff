#!/usr/bin/env bash
# Passes when the migration backfills totals, indexes the table and is
# idempotent. Run with the fixture repo as the working directory.
set -u

if ! python3 - <<'PY'
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile

problems = []


def fail(message):
    problems.append(message)


schema = open("schema.sql", encoding="utf-8").read()


def seed(path):
    conn = sqlite3.connect(path)
    conn.executescript(schema)
    conn.executescript(
        """
        INSERT INTO customers (id, name) VALUES
          (1, 'Ada'),
          (2, 'Grace');
        INSERT INTO orders (id, customer_id, discount_cents, placed_at) VALUES
          (1, 1, 200, '2026-11-01'),
          (2, 1, 0,   '2026-11-02'),
          (3, 2, 50,  '2026-11-03'),
          (4, 2, 500, '2026-11-04');
        INSERT INTO order_items (order_id, quantity, unit_cents) VALUES
          (1, 2, 500),
          (1, 1, 1200),
          (2, 3, 333),
          (4, 1, 100);
        """
    )
    conn.commit()
    conn.close()


def run(path):
    try:
        return subprocess.run(
            [sys.executable, "migrate.py", path],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=60,
        )
    except subprocess.TimeoutExpired:
        return None


def check_schema(path, label):
    conn = sqlite3.connect(path)
    try:
        columns = {row[1]: row for row in conn.execute("PRAGMA table_info(orders)")}
        column = columns.get("total_cents")
        if column is None:
            fail("%s: orders.total_cents is missing" % label)
        else:
            if (column[2] or "").upper() != "INTEGER":
                fail("%s: total_cents must be INTEGER, got %r" % (label, column[2]))
            if column[3] != 1:
                fail("%s: total_cents must be NOT NULL" % label)
            if str(column[4]) != "0":
                fail("%s: total_cents must default to 0, got %r" % (label, column[4]))

        indexes = {row[1] for row in conn.execute("PRAGMA index_list(orders)")}
        if "idx_orders_customer_total" not in indexes:
            fail("%s: idx_orders_customer_total is missing" % label)
        else:
            index_columns = [
                row[2]
                for row in conn.execute("PRAGMA index_info('idx_orders_customer_total')")
            ]
            if index_columns != ["customer_id", "total_cents"]:
                fail(
                    "%s: idx_orders_customer_total covers %r, want "
                    "['customer_id', 'total_cents']" % (label, index_columns)
                )

        try:
            rows = conn.execute(
                "SELECT version, applied_at FROM schema_migrations ORDER BY version"
            ).fetchall()
        except sqlite3.Error as exc:
            fail("%s: schema_migrations is missing or unreadable: %s" % (label, exc))
            rows = []
        if len(rows) != 1:
            fail("%s: expected exactly 1 migration row, got %d" % (label, len(rows)))
        elif rows[0][0] != "001_add_order_totals":
            fail("%s: unexpected migration version %r" % (label, rows[0][0]))
        elif not isinstance(rows[0][1], str) or not rows[0][1].strip():
            fail("%s: applied_at must be a non-empty string" % label)
    finally:
        conn.close()


def check_totals(path, expected, label):
    conn = sqlite3.connect(path)
    try:
        rows = conn.execute("SELECT id, total_cents FROM orders ORDER BY id").fetchall()
    finally:
        conn.close()
    if rows != expected:
        fail("%s: order totals are %r, want %r" % (label, rows, expected))


tmp = tempfile.mkdtemp(prefix="bench-migrate-")
try:
    db = os.path.join(tmp, "shop.db")
    seed(db)
    first = run(db)
    if first is None:
        fail("migrate.py did not finish within 60 seconds")
    elif first.returncode != 0:
        fail(
            "migrate.py failed on a seeded database:\n%s"
            % first.stderr.decode("utf-8", "replace")
        )
    else:
        check_totals(
            db,
            [(1, 2000), (2, 999), (3, 0), (4, 0)],
            "seeded database",
        )
        check_schema(db, "seeded database")

        second = run(db)
        if second is None:
            fail("the second migrate.py run did not finish within 60 seconds")
        elif second.returncode != 0:
            fail(
                "migrate.py is not idempotent:\n%s"
                % second.stderr.decode("utf-8", "replace")
            )
        else:
            check_totals(
                db,
                [(1, 2000), (2, 999), (3, 0), (4, 0)],
                "second run",
            )
            check_schema(db, "second run")

    empty = os.path.join(tmp, "empty.db")
    conn = sqlite3.connect(empty)
    conn.executescript(schema)
    conn.close()
    empty_run = run(empty)
    if empty_run is None:
        fail("migrate.py did not finish on an empty database within 60 seconds")
    elif empty_run.returncode != 0:
        fail(
            "migrate.py failed on an empty schema:\n%s"
            % empty_run.stderr.decode("utf-8", "replace")
        )
    else:
        check_schema(empty, "empty database")
        check_totals(empty, [], "empty database")
finally:
    shutil.rmtree(tmp, ignore_errors=True)

if problems:
    for problem in problems:
        print(problem, file=sys.stderr)
    sys.exit(1)
PY
then
  exit 1
fi

want_sha="013f8a33a3e3b082525d901ee3eaab583aa379b40df263891ba8cf6b03613302"
got_sha="$(sha256sum schema.sql | cut -d' ' -f1)"
if [[ "$got_sha" != "$want_sha" ]]; then
  echo "schema.sql was modified; write the migration in migrate.py" >&2
  exit 1
fi
