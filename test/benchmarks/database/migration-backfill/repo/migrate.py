"""Apply the order-totals migration."""

import sqlite3
import sys


def main(path):
    conn = sqlite3.connect(path)
    conn.execute(
        "ALTER TABLE orders ADD COLUMN total_cents INTEGER NOT NULL DEFAULT 0"
    )
    conn.commit()
    conn.close()
    print("migrated", path)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "shop.db")
