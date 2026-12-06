# conversion-report

The quarterly conversion score table. `report.py` prints it from `values.json`,
the same file the dashboard is built from.

- `chart.png` — the dashboard export (an image; nothing reads it at runtime).
- `values.json` — one number per quarter, keys `q1`..`q4`.
- `data.csv` — the numbers from the previous quarter's deck, kept for the trend view.
- `report.py` — prints the table and the total.

    python3 report.py
