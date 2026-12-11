# Task: make bills exact to the minor unit

Category: data

Scope: currency.py, allocate.py, invoice.py

Read only: README.md, currency.py, allocate.py, invoice.py, tests/test_bills.py

Where to look: `to_minor`/`from_minor` in currency.py, `allocate` in allocate.py, `build` in invoice.py.

Do not touch: tests/, README.md.

Customers report invoices a cent off, yen bills with decimals, and split bills
where the shares do not add up or the wrong person pays the extra cent. The code
uses floats and rounds in the wrong places. README.md is the contract.
- No float anywhere in the money path; every currency's own minor unit.
- `allocate` is largest remainder exactly as README.md describes, including
  ties, negative totals, zero weights and Decimal weights; shares always sum to
  the total.
- Rounding is half to even, once per line and once for tax on the subtotal.
- Invalid input (unknown currency, too many places, percentages outside 0..100,
  bad quantities or weights) raises `ValueError`.
- Keep the function names and signatures.
Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
