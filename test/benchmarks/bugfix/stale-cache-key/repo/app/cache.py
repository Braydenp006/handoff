"""A small memo cache.

The caller passes the key and a thunk; the thunk runs only on a miss, so a
cache hit costs nothing but a dictionary lookup. `clear` drops every entry,
which is the only way the cache loses an answer it already has.
"""


class MemoCache:
    def __init__(self):
        self._store = {}
        self.computations = 0
        self.hits = 0

    def get_or_compute(self, key, thunk):
        if key in self._store:
            self.hits += 1
            return self._store[key]
        self.computations += 1
        value = thunk()
        self._store[key] = value
        return value

    def clear(self):
        self._store.clear()

    def __len__(self):
        return len(self._store)
