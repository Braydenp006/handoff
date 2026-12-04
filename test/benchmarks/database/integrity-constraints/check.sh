#!/usr/bin/env bash
# Passes when the schema rejects every invalid inventory write while repo.py
# still works for valid data. Run with the fixture repo as the working directory.
set -u

if ! python3 - <<'PY'
import sqlite3
import sys

import repo

problems = []


def fail(message):
    problems.append(message)


try:
    conn = repo.connect()
    repo.init(conn)
except sqlite3.Error as exc:
    print("schema.sql could not be loaded: %s" % exc, file=sys.stderr)
    sys.exit(1)


def rejected(sql, params, label):
    try:
        conn.execute(sql, params)
    except sqlite3.IntegrityError:
        conn.rollback()
        return
    except sqlite3.DatabaseError as exc:
        conn.rollback()
        fail("%s raised %s instead of IntegrityError" % (label, type(exc).__name__))
        return
    conn.rollback()
    fail("%s was accepted" % label)


try:
    repo.add_warehouse(conn, 1, "north")
    repo.add_warehouse(conn, 2, "south")
    repo.add_product(conn, "SKU-1", "Widget", 1250)
    repo.add_product(conn, "SKU-2", "Gadget", 800)
    repo.add_stock(conn, "SKU-1", 1, 10)
    repo.add_stock(conn, "SKU-1", 2, 4)
    repo.add_stock(conn, "SKU-2", 1, 0)
    first = repo.reserve(conn, "SKU-1", 1, 3, 1765000000)
    if first != 1:
        fail("repo.reserve returned id %r, want 1" % first)
except (sqlite3.Error, ValueError) as exc:
    print("the valid setup failed: %s: %s" % (type(exc).__name__, exc), file=sys.stderr)
    sys.exit(1)

try:
    repo.reserve(conn, "SKU-1", 2, 5, 1765000000)
except ValueError:
    pass
except sqlite3.Error as exc:
    fail("repo.reserve raised %s for a normal shortage" % type(exc).__name__)
else:
    fail("repo.reserve allowed a reservation larger than the stock")

rejected(
    "INSERT INTO products (sku, name, price_cents) VALUES ('SKU-3', 'Thing', 0)",
    (),
    "a product with price 0",
)
rejected(
    "INSERT INTO products (sku, name, price_cents) VALUES ('SKU-4', '   ', 100)",
    (),
    "a product with a blank name",
)
rejected(
    "INSERT INTO products (sku, name, price_cents) VALUES ('SKU-1', 'Clone', 100)",
    (),
    "a duplicate product sku",
)
rejected(
    "INSERT INTO warehouses (id, code) VALUES (3, 'north')",
    (),
    "a duplicate warehouse code",
)
rejected(
    "INSERT INTO stock (product_sku, warehouse_id, quantity) VALUES ('SKU-2', 1, -1)",
    (),
    "negative stock",
)
rejected(
    "INSERT INTO stock (product_sku, warehouse_id, quantity) VALUES ('SKU-404', 1, 5)",
    (),
    "stock for an unknown product",
)
rejected(
    "INSERT INTO stock (product_sku, warehouse_id, quantity) VALUES ('SKU-2', 99, 5)",
    (),
    "stock in an unknown warehouse",
)
rejected(
    "INSERT INTO stock (product_sku, warehouse_id, quantity) VALUES ('SKU-1', 1, 5)",
    (),
    "a duplicate stock row",
)
rejected(
    "INSERT INTO reservations (product_sku, warehouse_id, quantity, expires_at) "
    "VALUES ('SKU-1', 1, 0, 100)",
    (),
    "a reservation with quantity 0",
)
rejected(
    "INSERT INTO reservations (product_sku, warehouse_id, quantity, expires_at) "
    "VALUES ('SKU-1', 1, 1, 0)",
    (),
    "a reservation with expires_at 0",
)
rejected(
    "INSERT INTO reservations (product_sku, warehouse_id, quantity, expires_at) "
    "VALUES ('SKU-2', 2, 1, 100)",
    (),
    "a reservation without a stock row",
)
rejected(
    "INSERT INTO reservations (product_sku, warehouse_id, quantity, expires_at) "
    "VALUES ('SKU-1', 1, 11, 100)",
    (),
    "a reservation larger than the stock",
)

cursor = None
try:
    cursor = conn.execute(
        "INSERT INTO reservations (product_sku, warehouse_id, quantity, expires_at) "
        "VALUES ('SKU-1', 1, 10, 100)"
    )
    conn.commit()
except sqlite3.IntegrityError:
    conn.rollback()
    fail("a reservation exactly equal to the stock was rejected")
except sqlite3.Error as exc:
    conn.rollback()
    fail("a valid reservation raised %s" % type(exc).__name__)

if cursor is not None:
    reservation_id = cursor.lastrowid
    rejected(
        "UPDATE reservations SET quantity = 11 WHERE id = ?",
        (reservation_id,),
        "an update above the stock",
    )
    rejected(
        "UPDATE reservations SET product_sku = 'SKU-2', warehouse_id = 1 WHERE id = ?",
        (reservation_id,),
        "moving a reservation to a pair without stock",
    )
    try:
        conn.execute(
            "UPDATE reservations SET quantity = 7 WHERE id = ?", (reservation_id,)
        )
        conn.commit()
    except sqlite3.DatabaseError as exc:
        conn.rollback()
        fail("a valid reservation update raised %s" % type(exc).__name__)
    else:
        quantity = conn.execute(
            "SELECT quantity FROM reservations WHERE id = ?", (reservation_id,)
        ).fetchone()
        if quantity is None or quantity[0] != 7:
            fail("the valid reservation update did not stick")

rejected(
    "DELETE FROM products WHERE sku = 'SKU-1'",
    (),
    "deleting a product that still has stock",
)
rejected(
    "DELETE FROM warehouses WHERE id = 1",
    (),
    "deleting a warehouse that still has stock",
)

try:
    second = repo.reserve(conn, "SKU-1", 2, 4, 1766000000)
except (sqlite3.Error, ValueError) as exc:
    fail("repo.reserve failed after the schema change: %s" % type(exc).__name__)
else:
    if not isinstance(second, int) or second < 1:
        fail("repo.reserve returned an invalid id: %r" % second)

try:
    conn.execute(
        "DELETE FROM stock WHERE product_sku = 'SKU-1' AND warehouse_id = 1"
    )
    conn.commit()
except sqlite3.DatabaseError as exc:
    conn.rollback()
    fail("deleting a stock row raised %s" % type(exc).__name__)
else:
    remaining = conn.execute(
        "SELECT COUNT(*) FROM reservations "
        "WHERE product_sku = 'SKU-1' AND warehouse_id = 1"
    ).fetchone()[0]
    if remaining != 0:
        fail(
            "deleting a stock row left %d reservation(s); expected a cascade"
            % remaining
        )

violations = conn.execute("PRAGMA foreign_key_check").fetchall()
if violations:
    fail("PRAGMA foreign_key_check reported %d violation(s)" % len(violations))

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
  "README.md:8cf3f64eadddfa9a60d11312a9a3272fdc0f79de165e614192fd00b8f1cbbfce" \
  "repo.py:079a6b332c4fe708318f9fa6ac1e99d86e50d3714c0bf2c4daa0ee6739e38af8"; do
  file="${pair%%:*}"
  want="${pair#*:}"
  if [[ "$(hash_of "$file")" != "$want" ]]; then
    echo "$file was modified; change schema.sql only" >&2
    exit 1
  fi
done
