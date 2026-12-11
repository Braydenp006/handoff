# weighted cache

`cache.Cache(capacity, clock, on_evict=None)` keeps values up to a total
**weight** of `capacity`, evicting the least recently used entries first.

- Weight: `sizing.weigh(value)`. A `str` or `bytes` weighs its length, a list
  or tuple weighs the sum of its items' weights, anything else weighs 1, and no
  value weighs less than 1 (so `""` and `[]` weigh 1, and `["", ""]` weighs 2).
- Expiry: `put(key, value, ttl=None)`; with a ttl the entry expires at
  `put time + ttl`, and it is expired once `clock.now() >= expires_at`. A ttl
  must be a number greater than 0, otherwise `ValueError` and nothing changes.
  `ttl=None` never expires, also when it replaces an entry that had one.
- Every public method (`get`, `peek`, `put`, `delete`, `__len__`,
  `__contains__`, `total_weight`) first removes every expired entry, reporting
  each as `on_evict(key, value, "expired")`, least recently used first.
  Expired entries are never returned or counted.
- Recency: `get` and `put` make the key the most recently used; `peek`,
  `__contains__` and a miss change nothing.
- `put` on a key that is present replaces it: `on_evict(key, old, "replaced")`.
  Then, while the total is over `capacity`, the least recently used *other*
  entry is evicted with reason `"capacity"`.
- A value heavier than `capacity` is never stored: the key's old entry, if any,
  is removed with `"replaced"`, then `on_evict(key, value, "rejected")`, and
  nothing else is evicted.
- `delete(key)` returns whether a live entry was removed and reports nothing.
  `get(key, default=None)` and `peek(key, default=None)` return `default` on a
  miss. `evictions` counts every `"capacity"` eviction.
