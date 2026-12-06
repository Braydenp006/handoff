# Task: list every item once across a listing that moves under you

Category: api

Scope: client.py, pagination.py

Read only: README.md, client.py, pagination.py, store.py, server.py, tests/test_client.py

Where to look: `client.list_all` in client.py and the paging helpers in pagination.py.

Do not touch: anything else.

`client.list_all(base_url)` walks the listing API (wire format in README.md; `store.py` with `server.py` run it in-process, so
no network is needed) and returns every item, newest first; `tests/test_client.py` covers the quiet case only.
- Every item in the store when the walk starts appears exactly once, newest
  first, and the result carries no duplicates at all.
- Items arriving at the head mid-walk may be returned or not, but each at most
  once, and they must not push an already-returned item into a later page nor
  hide an item not yet returned.
- A `429`, with or without `Retry-After`, must not lose the items already
  collected and must not collect them again: the walk continues where it stopped.
- A single page is attempted at most **3 times**; when the last attempt fails,
  `ApiError(status, body)` is raised and no partial list is returned. A
  `Retry-After` value is honoured, but never waited for longer than 0.1s, and
  every other retry waits no longer than 0.04s.
- `ApiError` and the signature `list_all(base_url, limit=2, timeout=2.0)` stay as
  they are, and `limit` still means "items per page".
Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
