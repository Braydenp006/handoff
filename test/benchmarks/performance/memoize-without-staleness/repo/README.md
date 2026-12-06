# checkout-pricing

The pricing side of the checkout, in integer cents.

- `catalog.py` — `Catalog`, the sku -> price table. `rows()` returns a snapshot;
  `set_price()` replaces a price in place while the catalog is in use.
- `pricing.py` — `invoice_total(catalog, lines)`, the basket total.
- `report.py` — `by_sku(catalog, lines)`, revenue per sku for the dashboard.
- `test_pricing.py` — small cases (`python3 -m unittest test_pricing`).

A line is a dict with `sku` and `qty`; callers keep their line dicts and change
`qty` as the basket is edited.
