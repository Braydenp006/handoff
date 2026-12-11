# Task: make the rate limiter exact and key clients correctly

Category: api

Scope: buckets.py, limiter.py, middleware.py

Read only: README.md, buckets.py, limiter.py, middleware.py, tests/test_limiter.py

Where to look: `Bucket` in buckets.py, `Limiter` in limiter.py, `handle` in middleware.py.

Do not touch: tests/, README.md.

Clients behind our proxies share one bucket, spoofed X-Forwarded-For headers
get fresh buckets, `Retry-After` is sometimes 0, and token counts drift. The
code uses floats and trusts every header. README.md is the contract.
- Token counts are exact for any int or float clock; a clock that goes
  backwards never removes tokens.
- `retry_after`, `remaining`, oversized costs, bad costs and `set_limit`
  behave exactly as README.md says.
- The client key follows README.md: api key, trusted proxies, the rightmost
  untrusted forwarded address, normalised IPv4 and IPv6, any header case.
- Keep `Decision`, `Limiter`, `handle` and their signatures.
Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
