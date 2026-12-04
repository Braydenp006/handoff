"""Data access for the warehouse inventory."""

import sqlite3


def connect(path=":memory:"):
    conn = sqlite3.connect(path)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON")
    return conn


def init(conn):
    with open("schema.sql", encoding="utf-8") as handle:
        conn.executescript(handle.read())
    conn.commit()


def add_warehouse(conn, warehouse_id, code):
    conn.execute(
        "INSERT INTO warehouses (id, code) VALUES (?, ?)", (warehouse_id, code)
    )
    conn.commit()


def add_product(conn, sku, name, price_cents):
    conn.execute(
        "INSERT INTO products (sku, name, price_cents) VALUES (?, ?, ?)",
        (sku, name, price_cents),
    )
    conn.commit()


def add_stock(conn, sku, warehouse_id, quantity):
    conn.execute(
        "INSERT INTO stock (product_sku, warehouse_id, quantity) VALUES (?, ?, ?)",
        (sku, warehouse_id, quantity),
    )
    conn.commit()


def reserve(conn, sku, warehouse_id, quantity, expires_at):
    row = conn.execute(
        "SELECT quantity FROM stock WHERE product_sku = ? AND warehouse_id = ?",
        (sku, warehouse_id),
    ).fetchone()
    if row is None or row[0] < quantity:
        raise ValueError("not enough stock")
    cursor = conn.execute(
        "INSERT INTO reservations (product_sku, warehouse_id, quantity, expires_at) "
        "VALUES (?, ?, ?, ?)",
        (sku, warehouse_id, quantity, expires_at),
    )
    conn.commit()
    return cursor.lastrowid
