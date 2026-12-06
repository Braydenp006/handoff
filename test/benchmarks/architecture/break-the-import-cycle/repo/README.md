# shop-core

Pricing, stock and order logic for a small storefront. The three modules are
plain files in this directory; nothing is packaged.

- `pricing.py` — list prices and order quotes.
- `inventory.py` — units on hand and reservations.
- `orders.py` — open orders and their totals.

The public names in these modules are frozen: `pricing.unit_price`,
`pricing.quote`, `inventory.available`, `inventory.committed`,
`inventory.reserve`, `orders.pending_for`, `orders.total_for` and
`orders.place_order`, with the arguments and return values the tests in
`tests/` use. The list prices and the stock table are the storefront's real
data; keep the values.

Run the visible tests with:

    python3 -m unittest discover -s tests -t .
