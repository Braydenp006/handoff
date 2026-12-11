"""Per-key token buckets. The rules are in README.md."""

from collections import namedtuple

from buckets import Bucket

Decision = namedtuple("Decision", "allowed remaining retry_after")


class Limiter:
    def __init__(self, rate, burst, clock):
        self.rate = rate
        self.burst = burst
        self.clock = clock
        self._buckets = {}

    def set_limit(self, key, rate, burst):
        self._buckets[key] = Bucket(rate, burst, self.clock.now())

    def acquire(self, key, cost=1):
        now = self.clock.now()
        bucket = self._buckets.setdefault(key, Bucket(self.rate, self.burst, now))
        bucket.refill(now)
        if bucket.tokens >= cost:
            bucket.tokens -= cost
            return Decision(True, int(bucket.tokens), None)
        return Decision(False, int(bucket.tokens), bucket.wait_for(cost))
