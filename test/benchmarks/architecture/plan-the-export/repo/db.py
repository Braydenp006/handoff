"""SQLite connections and schema setup."""

import sqlite3


def connect(path="store.db"):
    conn = sqlite3.connect(path)
    conn.row_factory = sqlite3.Row
    return conn
