# ratelimit

## limiter.py

`Limiter(rate, burst, clock)` keeps one token bucket per key. `rate` is tokens
per second and `burst` the bucket size, both positive ints. `clock.now()`
returns seconds as an int or float. Token counts are exact (no float drift).

- A key's bucket starts full (`burst` tokens) the first time it is seen.
- Before every decision the bucket refills by `elapsed * rate`, capped at its
  burst. If the clock went backwards, nothing refills and the bucket keeps its
  later timestamp.
- `acquire(key, cost=1)` returns `Decision(allowed, remaining, retry_after)`.
  `cost` must be an int of at least 1, otherwise `ValueError` and nothing
  changes. When there are at least `cost` tokens they are taken:
  `allowed=True`, `retry_after=None`. Otherwise nothing is taken,
  `allowed=False`, and `retry_after` is the seconds until `cost` tokens will be
  there, rounded **up** to a whole millisecond (`0.001`), as a float. A cost
  larger than the bucket's burst can never succeed: `allowed=False`,
  `retry_after=None`.
- `remaining` is always the whole tokens left after the decision (rounded down).
- `set_limit(key, rate, burst)` gives one key its own limit. The bucket first
  refills up to now at its old rate, then keeps its tokens, capped at the new
  burst. A key that was never seen starts full at the new burst.

## middleware.py

`handle(request, limiter, trusted_proxies=())` decides one HTTP request.
`request` has `.headers` (a dict whose keys may be in any case) and
`.remote_addr`. It returns `(status, headers)`: `(200, {...})` or
`(429, {...})`, and always sets `X-RateLimit-Remaining`. A 429 also sets
`Retry-After` to the whole seconds to wait, rounded up (at least `"1"`), or
omits it when the request can never succeed.

The key is `"key:" + the X-Api-Key header` when that header is present and not
blank, otherwise `"ip:" + the client address`. The client address is
`remote_addr`, unless `remote_addr` is one of `trusted_proxies`: then it is the
rightmost address in `X-Forwarded-For` (comma separated, spaces ignored) that is
not a trusted proxy, or `remote_addr` itself when every entry is trusted or the
header is missing. Addresses are compared and keyed in their normal form: an
IPv4-mapped IPv6 address (`::ffff:10.0.0.1`) is its IPv4 address, IPv6 is
lower case and compressed (`2001:DB8:0:0::1` is `2001:db8::1`). An entry that is
not an address is skipped. The cost of a request is the `X-Cost` header when it
is a decimal integer of at least 1, otherwise 1.
