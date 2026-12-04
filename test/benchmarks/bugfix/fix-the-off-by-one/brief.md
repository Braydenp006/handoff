# Task: fix the off-by-one in pagination

Category: bugfix

Scope: paginate.py

Read only: paginate.py, test_paginate.py

Do not touch: test_paginate.py.

`paginate.page(items, n, size)` must return page `n` of `items`, where each
page holds `size` items and pages are zero-based: page 0 of `[1..7]` with
`size` 3 is `[1, 2, 3]`, and page 2 is the partial page `[7]`. It currently
skips an item at the start of every page. Fix `paginate.py` only: the tests
in `test_paginate.py` are correct and must stay byte-for-byte unchanged.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
