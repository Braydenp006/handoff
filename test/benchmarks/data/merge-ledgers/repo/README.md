# ledgers

Three ledger extracts, one per source system:

- `data/ledger_a.csv` — the billing export, comma separated.
- `data/ledger_b.csv` — the payments export, comma separated.
- `data/ledger_c.json` — the adjustments feed, a JSON array.

They overlap: the same entry can appear in more than one extract, because a
source re-exports it when something about it changes. `python3 merge.py` folds
all three into `merged.csv` (`--out PATH` and a list of files merge other
extracts instead).

`ledger/sources.py` reads the files, `ledger/times.py` handles the timestamps
and `ledger/amounts.py` handles the money.
