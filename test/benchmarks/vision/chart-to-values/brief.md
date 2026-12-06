# Task: read the bar chart into values.json

Category: vision

Scope: values.json, data.csv

Read only: chart.png, values.json, data.csv, report.py

Where to look: chart.png (the four bars against the score axis) and report.py (how it reads values.json).

Do not touch: chart.png, report.py.

`report.py` prints the quarterly conversion table from `values.json`, and
`values.json` is empty. The numbers are in `chart.png`, the dashboard export: one
bar per quarter, no value printed on any bar, so measure each bar against the
score axis.

Fill `values.json` with one number per quarter under the keys `q1`..`q4`, each
within 5 percent of the bar it belongs to. Do not edit or redraw `chart.png`.

`data.csv` holds the numbers from the previous quarter's deck. They are not this
quarter's numbers, and once `values.json` is filled they must not be left in the
repository as a second, wrong source for the same table: delete `data.csv`.

`python3 report.py` must print the table and the total once the values are in.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, commands run, uncertainties.
