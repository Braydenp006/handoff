# Task: remove the N+1 queries from the order summary

Category: performance

Scope: report.py

Read only: report.py

Do not touch: anything else.

`report.summarize(conn, order_ids)` builds one row per existing order, in input order, with the
customer name and total. It currently runs two queries per order, which is an N+1. The database
has at most 500 requested ids.

Rewrite `summarize` so a call executes **at most 3 SQL statements total**, whatever the number
of ids. The check counts every statement with sqlite3's trace callback, so hiding queries in
`cursor()` or `executemany()` does not help. Preserve the exact output shape and order, return
one row for each occurrence of an existing id (duplicates included), skip ids that do not exist,
and return `[]` for an empty list without querying. Do not change the signature.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
