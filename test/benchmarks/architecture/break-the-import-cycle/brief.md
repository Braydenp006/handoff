# Task: break the import cycle in the storefront core

Category: architecture

Scope: the Python modules in the repository root, plus any new module you add
there.

Read only: README.md, pricing.py, inventory.py, orders.py, tests/test_api.py

Do not touch: tests/test_api.py, README.md. Do not change the list prices, the
stock table or any file's public names.

`shop-core` holds the storefront's pricing, stock and order logic. It imports
badly: no matter which of its modules a caller imports first, the import fails
and the program never starts. The storefront needs all three modules to be
importable again, each on its own and in any order, while the API callers
already use stays exactly as it is.

Required behaviour:

- `import pricing`, `import inventory` and `import orders` each succeed on a
  fresh interpreter, in any order, with no side effects beyond defining the
  modules. Nothing may be pre-imported for the caller.
- `pricing.unit_price(sku)`, `pricing.quote(lines)`, `inventory.available(sku)`,
  `inventory.committed(sku)`, `inventory.reserve(sku, qty)`,
  `orders.pending_for(sku)`, `orders.total_for(lines)` and
  `orders.place_order(lines)` keep their names, their arguments and their
  results. `tests/test_api.py` is their contract, and the numbers in it are the
  storefront's real data.
- `quote` still waives shipping when every line is covered by the units on
  hand and charges the flat fee otherwise; `committed` is still on-hand minus
  what open orders claim; `place_order` still claims its units and numbers
  orders from `ORD-0001` upwards.
- The modules must depend on each other by importing at module level only.
  Importing another module inside a function body is not a fix here: it hides
  the cycle from the import machinery instead of removing it, and it will be
  rejected.
- Do not reach for `importlib`, `__import__`, `sys.modules`, `exec` or `eval`
  to dodge the problem, and do not weaken the visible tests.

You are free to add modules, split responsibilities and move data between the
modules you own, as long as the names and results above stay put.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
