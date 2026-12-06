# Task: list every item once across a listing that moves under you

Category: api

Scope: client.py, pagination.py

Read only: README.md, client.py, pagination.py, store.py, server.py,
tests/test_client.py

Do not touch: anything else.

`client.list_all(base_url)` walks the listing API and returns every item,
newest first. The API and its wire format are described in README.md, and
`store.py` with `server.py` run the same API in-process, so nothing here needs
a network. `tests/test_client.py` covers the quiet case only: a store that no
one touches and a server that never complains.

Make `list_all` hold up against a live listing:

- Every item that exists in the store when the walk starts must appear in the
  result exactly once, newest first.
- Items that arrive at the head while the walk is in progress may be returned
  or not, but each one at most once, and they must not push an item that was
  already returned back into a later page, nor hide an item that has not been
  returned yet. The result carries no duplicates at all.
- A `429` answer, with or without `Retry-After`, must not lose the items
  already collected and must not collect them again: the walk continues where
  it stopped.
- A single page is attempted at most **3 times**. When the last attempt fails,
  `ApiError(status, body)` is raised and no partial list is returned. A
  `Retry-After` value is honoured, but never waited for longer than 0.1s, and
  every other retry waits no longer than 0.04s.
- `ApiError` and the signature of `list_all(base_url, limit=2, timeout=2.0)`
  stay as they are, and `limit` still means "items per page".

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
