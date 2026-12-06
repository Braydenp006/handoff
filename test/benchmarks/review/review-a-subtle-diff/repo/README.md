# rates-page

The checkout page reads a window of ledger entries, converts each one with the
account's rate and renders the daily summary.

- `ledger.py` — the append-only entries and `window()`.
- `checkout.py` — `totals()` and `page()`.
- `client.py` — `get_json()` for the rates endpoint.
- `store.py` — batch files on disk.
- `report.py` — the summary lines.
- `tests/` — `python3 -m unittest discover -s tests`.

`change.diff` is the change under review: the files above are its result.
