# Storefront service

A tiny dict-router API with three stable pieces:

- `app.py` — routes. `GET /report` is the only route today.
- `auth.py` — `require_admin(headers)` raises `PermissionError` unless
  `X-Role: admin`.
- `report.py` — `monthly_report()` returns the month, revenue and order count.

`db.py` owns connections and schema setup. `tests/test_report.py` is the
contract for the report shape and must not change.

New features belong in their own module and are wired into `app.py`; keep the
router free of business logic.
