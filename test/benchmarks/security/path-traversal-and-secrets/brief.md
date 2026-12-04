# Task: close the traversal and secret leaks in the file service

Category: security

Scope: share.py, settings.py

Read only: share.py, settings.py, public/hello.txt, public/nested/ok.txt

Do not touch: public/hello.txt, public/nested/ok.txt.

`share.py` maps request paths under `public/` and exposes an admin
diagnostics endpoint. Three problems are known:

1. `resolve_path(root, request_path)` joins the raw path, so `../`, a
   percent-encoded `%2e%2e%2f` or a symlink can escape the root. It must decode
   percent escapes, reject NUL bytes, and return the real path only when it is
   inside the real root; otherwise raise `PermissionError`. A leading slash in
   the URL path is allowed and still means "relative to root".
2. `redact_headers(headers)` returns every value, including `Authorization`,
   `Cookie` and `X-Admin-Token`. Return a new dict (do not mutate the input)
   that replaces the values of those three headers, matched case-insensitively,
   with the exact string `[redacted]` and leaves all other headers alone.
3. `settings.py` hardcodes the admin token. Read `ADMIN_TOKEN` from the
   environment instead, strip surrounding whitespace, and raise `RuntimeError`
   at import time when it is missing or empty. No token literal may remain.
   `is_admin` must compare the `X-Admin-Token` header case-insensitively using
   `hmac.compare_digest`.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
