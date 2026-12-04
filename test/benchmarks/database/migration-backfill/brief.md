# Task: write the order totals migration

Category: database

Scope: migrate.py

Read only: schema.sql

Do not touch: schema.sql.

`schema.sql` is the current database: `orders` has a `discount_cents` and
`order_items` records individual lines. Reports need a stored order total, and
the migration has to be safe to run on production more than once.

Implement `migrate.py` so `python3 migrate.py <path-to-sqlite-db>` (default
`shop.db`) applies one migration:

1. Create `schema_migrations(version TEXT PRIMARY KEY, applied_at TEXT NOT NULL)`
   if it does not exist.
2. If version `001_add_order_totals` is already recorded, do nothing and exit 0.
3. Otherwise, in one transaction:
   - add `orders.total_cents INTEGER NOT NULL DEFAULT 0`;
   - backfill every existing order with
     `max(0, sum(quantity * unit_cents) - discount_cents)`, where an order with
     no items sums to zero;
   - create `idx_orders_customer_total` on `orders(customer_id, total_cents)`;
   - record `001_add_order_totals` in `schema_migrations` with a non-empty
     `applied_at`.
4. Leave the database usable if the script is run again: no duplicate rows, no
   error, no changed totals.

Use only the standard library. Keep the optional path argument, so the check can
point the script at a throwaway database. The check may run the script against
an empty schema, so do not assume rows exist.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
