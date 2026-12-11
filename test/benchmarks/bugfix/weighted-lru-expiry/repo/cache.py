"""A weighted LRU cache with per-entry expiry. The rules are in README.md."""

from recency import Recency
from sizing import weigh


class _Entry:
    __slots__ = ("value", "weight", "expires_at")

    def __init__(self, value, weight, expires_at):
        self.value = value
        self.weight = weight
        self.expires_at = expires_at


class Cache:
    def __init__(self, capacity, clock, on_evict=None):
        self.capacity = capacity
        self.clock = clock
        self.on_evict = on_evict
        self.evictions = 0
        self._entries = {}
        self._recency = Recency()
        self._weight = 0

    def _report(self, key, value, reason):
        if self.on_evict is not None:
            self.on_evict(key, value, reason)

    def _expired(self, entry):
        return entry.expires_at is not None and self.clock.now() > entry.expires_at

    def get(self, key, default=None):
        entry = self._entries.get(key)
        if entry is None:
            return default
        if self._expired(entry):
            del self._entries[key]
            self._recency.remove(key)
            self._weight -= entry.weight
            self._report(key, entry.value, "expired")
            return default
        return entry.value

    def peek(self, key, default=None):
        return self.get(key, default)

    def __contains__(self, key):
        return key in self._entries

    def __len__(self):
        return len(self._entries)

    def total_weight(self):
        return self._weight

    def delete(self, key):
        entry = self._entries.pop(key, None)
        if entry is None:
            return False
        self._recency.remove(key)
        self._weight -= entry.weight
        return True

    def put(self, key, value, ttl=None):
        weight = weigh(value)
        old = self._entries.get(key)
        expires_at = None if ttl is None else self.clock.now() + ttl
        self._entries[key] = _Entry(value, weight, expires_at)
        self._recency.touch(key)
        self._weight += weight
        if old is not None:
            self._report(key, old.value, "replaced")
        while self._weight > self.capacity and self._entries:
            victim = self._recency.oldest_first()[0]
            entry = self._entries.pop(victim)
            self._recency.remove(victim)
            self._weight -= entry.weight
            self.evictions += 1
            self._report(victim, entry.value, "capacity")
