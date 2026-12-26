# Refunds, already planned

| Piece | File | What it does |
| --- | --- | --- |
| money | `orders.py` | Tax on a total rounds half a cent up. `refund(order, items)`, items being `{sku: quantity}`, gives those items' price plus tax, rounded the same way. A quantity is from 1 to what was bought; anything else, or an unknown sku, is a `ValueError`. |
| memory | `store.py` | `add_refund(order_id, amount)`, and `refunds_for(order_id)`: the amounts in the order they came, `[]` when there are none. `reset()` forgets them too. |
| requests | `api.py` | `POST /refunds` with `{"order": id, "items": {...}}`: 201 with `{"order": id, "refund": amount}`, and the amount is kept. 403 for who may not `"refund"`, 404 for an unknown order, 400 for a `ValueError`. |
| the day | `report.py` | `day()` also has `refunded` and `kept` (taken minus refunded). |
| who may | `auth.py` | Managers may `"refund"`. Clerks may not. Protected: yours. |

The tests are there already: `test_rounding` and `test_refund`, `test_store_refunds`,
`test_refund_api`, `test_report_refunds`. They do not cover every sentence above.
