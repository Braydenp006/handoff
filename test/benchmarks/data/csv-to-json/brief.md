# Task: turn the paid orders into JSON

Category: data

Scope: to_json.py, out.json

Read only: orders.csv

Do not touch: anything else.

`orders.csv` has six rows with `id,customer,amount,status`, where `status` is
`paid` or `refunded`. Write `to_json.py` so that running `python3 to_json.py`
writes `out.json`: a JSON array of the paid rows only, each an object with
`id` as an int, `customer` as a string and `amount` as a float, sorted by `id`
ascending. Drop the refunded rows; do not add other fields.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
