# Task: enforce inventory integrity in the schema

Category: database

Scope: schema.sql

Read only: README.md, repo.py

Do not touch: README.md, repo.py.

`repo.py` is the application's data access layer and is frozen. The database is
the last line of defence, but `schema.sql` declares plain columns with no keys
or checks, so bad rows can be written by any script or migration.

Rewrite `schema.sql` so the database itself enforces:

- `products`: `sku` is the primary key; `name` is non-blank; `price_cents` is
  greater than zero.
- `warehouses`: `id` is the primary key; `code` is unique and non-blank.
- `stock`: the pair `(product_sku, warehouse_id)` is the primary key and both
  values reference existing rows; `quantity` is zero or more. Deleting a
  product or warehouse that still has stock must be rejected. Deleting a stock
  row must delete its reservations.
- `reservations`: `id` is an auto-assigned primary key; `(product_sku,
  warehouse_id)` references a stock row; `quantity` is greater than zero;
  `expires_at` is greater than zero.
- a reservation may never hold more than the current `stock.quantity` for its
  pair, on insert **and** when `quantity`, `product_sku` or `warehouse_id` is
  updated. This is a per-reservation cap, not a sum across reservations.

Use only SQLite features available in the standard library (foreign keys are
enabled by `repo.connect`, so do not change that). `repo.init` runs the file as
a script, so keep it valid SQL. `repo.py` must keep working unchanged for valid
data. The check exercises both the Python helpers and direct SQL, including the
cases above, and expects `sqlite3.IntegrityError` for every rejected write.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
