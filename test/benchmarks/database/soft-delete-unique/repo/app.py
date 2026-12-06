"""Data access for the accounts database."""

import sqlite3
from pathlib import Path

MIGRATIONS = Path(__file__).with_name("migrations")


def connect(path=":memory:"):
    conn = sqlite3.connect(path)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON")
    return conn


def init(conn):
    with open("schema.sql", encoding="utf-8") as handle:
        conn.executescript(handle.read())
    conn.commit()


def migrate(conn):
    for path in sorted(MIGRATIONS.glob("*.sql")):
        conn.executescript(path.read_text(encoding="utf-8"))
    conn.commit()


def register(conn, email, display_name, created_at):
    cursor = conn.execute(
        "INSERT INTO users (email, display_name, created_at) VALUES (?, ?, ?)",
        (email, display_name, created_at),
    )
    conn.commit()
    return cursor.lastrowid


def soft_delete(conn, user_id, at):
    conn.execute("UPDATE users SET deleted_at = ? WHERE id = ?", (at, user_id))
    conn.commit()


def restore(conn, user_id):
    conn.execute("UPDATE users SET deleted_at = NULL WHERE id = ?", (user_id,))
    conn.commit()


def live_for_email(conn, email):
    return conn.execute(
        "SELECT * FROM users "
        "WHERE deleted_at IS NULL AND lower(trim(email)) = lower(trim(?))",
        (email,),
    ).fetchone()
