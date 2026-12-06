# Task: rename the currency helper and move it to the formatting module

Category: refactor

Scope: shop/pricing.py, shop/formatting.py, shop/report.py, shop/plugins.py, config/handlers.json, README.md

Read only: README.md, shop/pricing.py, shop/formatting.py, shop/report.py, shop/plugins.py, config/handlers.json

Do not touch: tests/test_shop.py. The tests in `tests/` describe the behaviour that must
survive, and they must pass exactly as they are.

The package renders cents as a currency string in one place. That helper is called
`format_total` today and it lives in `shop/pricing.py`. It must be called `render_amount` and it
must live in `shop/formatting.py`, next to the other display helpers. `shop/pricing.py` keeps the
order arithmetic and nothing else.

Required behaviour after the change:

- `shop.formatting.render_amount(cents)` takes an integer number of cents and returns the same
  string `format_total` returned for the same input, including for zero, negative and
  four-digit amounts.
- The report built by `shop/report.py` is byte-for-byte the same as today.
- The plugin path keeps working: a handler named in `config/handlers.json` still renders an
  amount, with its configured offset applied, and which module and helper a handler calls stays
  something the config names rather than something `shop/plugins.py` hard-codes.
- The name `format_total` must not survive anywhere in the repository — not in Python, not in
  the JSON config, not in the README. Callers must reach the new name, wherever they are and
  however they reach it.
- Everything else in `shop/formatting.py` and `shop/pricing.py` keeps working.

Fix the whole repository, not just the files you happen to open first. Update the README's module
notes so they describe the package as it is now.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, the commands you ran, uncertainties.
