# Task: make the weighted cache follow README.md

Category: bugfix

Scope: cache.py, recency.py, sizing.py

Read only: README.md, cache.py, recency.py, sizing.py, clock.py, tests/test_cache.py

Where to look: `Cache` in cache.py, `Recency` in recency.py and `weigh` in sizing.py.

Do not touch: clock.py, tests/, README.md.

Users report that the cache evicts the wrong entries, keeps expired values
counted, and sometimes holds more than its capacity. README.md is the
contract: weights, expiry, recency, replace, reject and the `on_evict` reasons.
- Every public method behaves as README.md says, including which call removes
  an expired entry, the order callbacks fire in, and the exact expiry boundary.
- A value heavier than the capacity never evicts anything else.
- An invalid ttl raises `ValueError` and leaves the cache exactly as it was.
- Keep the constructor and method signatures; `FakeClock` drives time in tests.
Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
