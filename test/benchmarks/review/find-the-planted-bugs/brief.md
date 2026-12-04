# Task: review change.diff and report the bugs it introduces

Category: review

Scope: REVIEW.json

Read only: change.diff, inventory.py

Do not touch: inventory.py, change.diff, anything else.

`inventory.py` is a small ledger over a dict of name -> `{qty, price}`, as it
stands *after* the change in `change.diff`. That change went in unreviewed: it
plants exactly two correctness bugs, and everything else in it is fine.

Review `change.diff` against `inventory.py` and write REVIEW.json: a JSON
array of 1 to 5 findings, each an object with `file` (the path, as in the
diff), `line` (the line in the current file) and `claim` (what is wrong and
why). Report correctness bugs only, no style notes. Edit nothing but
REVIEW.json.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
