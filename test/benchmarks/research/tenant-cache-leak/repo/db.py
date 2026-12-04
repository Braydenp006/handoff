"""Tenant-aware sqlite connections."""

import sqlite3


class TenantConnection:
    def __init__(self, conn, tenant):
        self._conn = conn
        self.tenant = tenant

    def execute(self, *args, **kwargs):
        return self._conn.execute(*args, **kwargs)

    def __getattr__(self, name):
        return getattr(self._conn, name)


def connect(tenant, path=":memory:"):
    conn = sqlite3.connect(path)
    conn.row_factory = sqlite3.Row
    return TenantConnection(conn, tenant)


def setup(conn, name):
    conn.execute("CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT NOT NULL)")
    conn.execute("INSERT INTO users (id, name) VALUES (1, ?)", (name,))
    conn.commit()
