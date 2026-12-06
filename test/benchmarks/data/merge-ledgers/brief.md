# Task: merge the ledger extracts into one table

Category: data

Scope: merge.py, ledger/, merged.csv

Read only: data/

Where to look: the three extracts in `data/` are one ledger seen by three source systems, so an id can repeat; read their formats first.

Do not touch: anything else.

`python3 merge.py` must fold the extracts into `merged.csv`; with `--out PATH` and a list of files it merges those instead. One row per entry id, sorted by id (plain string order), header `id,date,amount`, trailing newline, compared byte for byte:

- `date` is the UTC calendar day (`YYYY-MM-DD`) of the newest instant seen for that id. The latest instant wins whatever zone each source wrote; on a tie the later file, then the later row, wins. A clock time is not an instant: `2026-03-02T23:40:00-05:00` is later than `2026-03-02T22:00:00Z`.
- `amount` is the winning row's amount rounded to whole cents half up (a trailing five rounds away from zero, either sign), as a plain two-decimal number: `1240.50`, `-3.13`. Sources write `$`, thousands commas, extra decimals, or JSON numbers.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
