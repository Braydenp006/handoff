# shop

A tiny order-reporting library. Amounts are integer cents everywhere; only the
display layer produces text.

## Modules

- `shop/pricing.py` — line and order arithmetic, discounts, and the display
  helper that turns cents into a currency string.
- `shop/formatting.py` — text helpers: `truncate` and `pad`, plus the display
  helpers that do not depend on pricing.
- `shop/report.py` — builds the plain-text order report.
- `shop/plugins.py` — the pluggable path: a handler is a named helper resolved
  at call time, so `config/handlers.json` decides what runs.

## Config

`config/handlers.json` names, for each handler, the module and the helper to
call. Nothing in `shop/plugins.py` mentions a helper name directly.

## Tests

```
python3 -m unittest discover -s tests -v
```
