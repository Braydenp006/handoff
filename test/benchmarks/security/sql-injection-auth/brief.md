# Task: remove the SQL injection from the auth module

Category: security

Scope: auth.py

Read only: auth.py, schema.sql

Do not touch: schema.sql, anything else.

`auth.py` builds two SQL statements by string interpolation. `login` can be bypassed with a
quote, and `search_users` treats `%` and `_` in the search term as wildcards.

Fix both functions:

- Use bound parameters, never interpolate the username or search term.
- `login(conn, username, password)` returns the user id for valid credentials
  and `None` for unknown users, wrong passwords and injection payloads. Keep
  using `hash_password` for stored hashes and compare them with
  `hmac.compare_digest`.
- `search_users(conn, term)` returns `[{"id": ..., "name": ...}]` ordered by
  name. `%`, `_` and `\` in `term` must match literally; use an `ESCAPE '\'`
  clause and escape the term before binding it.
- Keep the function signatures and return shapes.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
