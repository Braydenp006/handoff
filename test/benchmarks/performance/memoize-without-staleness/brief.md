# Task: price a big basket without rereading the catalog for every line

Category: performance

Scope: pricing.py, report.py, catalog.py

Read only: pricing.py, report.py, catalog.py, test_pricing.py, README.md

Where to look: `pricing.invoice_total`, `report.by_sku`, and how `Catalog.rows()` in `catalog.py` is read.

Do not touch: test_pricing.py, README.md, anything else.

`pricing.invoice_total(catalog, lines)` and `report.by_sku(catalog, lines)` are correct, but the work they do grows with the basket times the catalog, which a real checkout cannot afford.

The inputs are mutable and are used again. `Catalog.set_price()` replaces a price in place while pricing is going on, the line dicts keep their identity and the caller edits `qty` between calls, and both functions are called again and again on the same objects. Every answer must reflect the catalog and the lines as they are at the moment of the call: an answer built from a price or a quantity seen earlier is a wrong answer, even when the numbers usually agree.

`check.sh` measures work, never wall time: it counts how many times the catalog is snapshotted through `Catalog.rows()`. Prices must keep coming from `Catalog.rows()`, and the number of reads it accepts is small and fixed however large the basket is.

Keep the signatures and the return shapes. `invoice_total` returns integer cents; `by_sku` returns `(sku, cents)` pairs in the order each sku first appears in `lines`. An unknown sku raises `KeyError`. Standard library only.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
