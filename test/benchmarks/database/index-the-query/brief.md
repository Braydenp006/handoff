# Task: add the indexes behind the dashboard queries

Category: database

Scope: tune.sql

Read only: schema.sql, queries.py

Do not touch: schema.sql, queries.py.

The dashboard calls `queries.recent_orders` (per-customer order history) and
`queries.order_total_cents` (one order's total). Both now scan their tables.
`schema.sql` is the deployed schema and `queries.py` is frozen, so the change
must be indexes in `tune.sql`, which is applied after the schema.

Add exactly these indexes:

- `idx_orders_customer_placed` on `orders(customer_id, placed_at)`;
- `idx_order_items_order` on `order_items(order_id)`.

`tune.sql` may contain comments and `CREATE INDEX` statements only: no table or
column changes, no drops, no query rewrites. The check seeds 40,000 orders and
120,000 items, runs `ANALYZE`, and verifies both queries still return the right
rows and that SQLite's query plan uses both indexes instead of scanning.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
