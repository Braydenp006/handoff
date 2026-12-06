# Task: break the import cycle in the storefront core

Category: architecture

Scope: the Python modules in the repository root, plus any new module you add there.

Read only: README.md, pricing.py, inventory.py, orders.py, tests/test_api.py

Where to look: the module-level imports in pricing.py, inventory.py and orders.py.

Do not touch: tests/test_api.py, README.md. Do not change the list prices, the stock table or any file's public names.

`shop-core` imports badly: whichever module a caller imports first, the import fails and the program
never starts; all three modules must import again, each on its own, in any order, with the API as it is.
- `import pricing`, `import inventory` and `import orders` each succeed on a fresh interpreter, in any order,
  with no side effects beyond defining the modules. Nothing may be pre-imported for the caller.
- `pricing.unit_price(sku)`, `pricing.quote(lines)`, `inventory.available(sku)`, `inventory.committed(sku)`,
  `inventory.reserve(sku, qty)`, `orders.pending_for(sku)`, `orders.total_for(lines)` and `orders.place_order(lines)`
  keep their names, arguments and results; `tests/test_api.py` is their contract and holds the real data.
- `quote` still waives shipping when every line is covered by the units on hand and charges the flat fee
  otherwise; `committed` is still on-hand minus what open orders claim; `place_order` still claims its units
  and numbers orders from `ORD-0001` upwards.
- Modules depend on each other by module-level imports only: importing another module inside a function
  body hides the cycle instead of removing it and will be rejected. No `importlib`, `__import__`,
  `sys.modules`, `exec` or `eval`, and do not weaken the visible tests.
- You may add modules and move data between the modules you own, provided the names and results stay put.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
