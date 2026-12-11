#!/usr/bin/env bash
# Passes when cache.Cache matches a plain reference model of README.md on
# thousands of random operations: weights, recency, expiry at the exact
# boundary, replace and reject, every eviction callback in order.
# Run with the fixture repo as the working directory.
set -u
set +e
output="$(timeout 60 python3 - <<'PY' 2>&1
import random
import sys

sys.path.insert(0, ".")
from cache import Cache  # noqa: E402
from clock import FakeClock  # noqa: E402
import sizing  # noqa: E402


def ref_weigh(v):
    if isinstance(v, (str, bytes)):
        w = len(v)
    elif isinstance(v, (list, tuple)):
        w = sum(ref_weigh(i) for i in v)
    else:
        w = 1
    return max(w, 1)


class Model:
    """README.md, written as plainly as possible: a list, oldest first."""

    def __init__(self, capacity, clock):
        self.capacity, self.clock, self.log, self.items, self.evictions = capacity, clock, [], [], 0

    def purge(self):
        now = self.clock.now()
        keep = []
        for it in self.items:
            if it[3] is not None and now >= it[3]:
                self.log.append((it[0], it[1], "expired"))
            else:
                keep.append(it)
        self.items = keep

    def find(self, key):
        for i, it in enumerate(self.items):
            if it[0] == key:
                return i
        return None

    def weight(self):
        return sum(it[2] for it in self.items)

    def get(self, key, default=None):
        self.purge()
        i = self.find(key)
        if i is None:
            return default
        it = self.items.pop(i)
        self.items.append(it)
        return it[1]

    def peek(self, key, default=None):
        self.purge()
        i = self.find(key)
        return default if i is None else self.items[i][1]

    def contains(self, key):
        self.purge()
        return self.find(key) is not None

    def length(self):
        self.purge()
        return len(self.items)

    def total_weight(self):
        self.purge()
        return self.weight()

    def delete(self, key):
        self.purge()
        i = self.find(key)
        if i is None:
            return False
        self.items.pop(i)
        return True

    def put(self, key, value, ttl=None):
        if ttl is not None and (isinstance(ttl, bool) or not isinstance(ttl, (int, float)) or not ttl > 0):
            raise ValueError
        self.purge()
        i = self.find(key)
        if i is not None:
            old = self.items.pop(i)
            self.log.append((key, old[1], "replaced"))
        w = ref_weigh(value)
        if w > self.capacity:
            self.log.append((key, value, "rejected"))
            return
        self.items.append([key, value, w, None if ttl is None else self.clock.now() + ttl])
        while self.weight() > self.capacity:
            j = next(j for j, it in enumerate(self.items) if it[0] != key)
            it = self.items.pop(j)
            self.evictions += 1
            self.log.append((it[0], it[1], "capacity"))


problems = []

for value, want in (("", 1), ("abc", 3), (b"ab", 2), ([], 1), (["", ""], 2),
                    (["ab", ("c", 7)], 4), (None, 1), (12345, 1), ((), 1)):
    got = sizing.weigh(value)
    if got != want:
        problems.append("weigh(%r) is %r, want %r" % (value, got, want))


def rand_value(rng):
    roll = rng.random()
    if roll < 0.55:
        return "x" * rng.randint(0, 7)
    if roll < 0.75:
        return ["y" * rng.randint(0, 3) for _ in range(rng.randint(0, 3))]
    if roll < 0.9:
        return rng.randint(0, 99)
    return b"z" * rng.randint(0, 12)


def rand_ttl(rng):
    roll = rng.random()
    if roll < 0.5:
        return None
    if roll < 0.9:
        return rng.choice([1, 2, 3, 0.5, 2.5, 5])
    return rng.choice([0, -1, True, "3"])


def run(seed, steps=2500):
    rng = random.Random(seed)
    capacity = rng.choice([1, 5, 8, 12, 20])
    c_clock, m_clock = FakeClock(), FakeClock()
    c_log = []
    cache = Cache(capacity, c_clock, on_evict=lambda k, v, r: c_log.append((k, v, r)))
    model = Model(capacity, m_clock)
    keys = ["k%d" % i for i in range(rng.choice([3, 6, 10]))]
    history = []
    for step in range(steps):
        op = rng.choice(["put"] * 5 + ["get"] * 3 + ["peek", "has", "len", "weight", "del", "tick", "tick"])
        key = rng.choice(keys)
        if op == "put":
            value, ttl = rand_value(rng), rand_ttl(rng)
            call = "put(%r, %r, ttl=%r)" % (key, value, ttl)
            want_err = got_err = None
            try:
                model.put(key, value, ttl)
            except ValueError:
                want_err = "ValueError"
            try:
                cache.put(key, value, ttl)
            except Exception as exc:
                got_err = type(exc).__name__
            got, want = got_err, want_err
        elif op == "get":
            call = "get(%r, 'miss')" % key
            got, want = cache.get(key, "miss"), model.get(key, "miss")
        elif op == "peek":
            call = "peek(%r, 'miss')" % key
            got, want = cache.peek(key, "miss"), model.peek(key, "miss")
        elif op == "has":
            call = "%r in cache" % key
            got, want = key in cache, model.contains(key)
        elif op == "len":
            call = "len(cache)"
            got, want = len(cache), model.length()
        elif op == "weight":
            call = "total_weight()"
            got, want = cache.total_weight(), model.total_weight()
        elif op == "del":
            call = "delete(%r)" % key
            got, want = cache.delete(key), model.delete(key)
        else:
            dt = rng.choice([0.5, 1, 1, 2, 3])
            c_clock.advance(dt)
            m_clock.advance(dt)
            call = "clock.advance(%r)" % dt
            got = want = None
        history.append(call)
        if got != want:
            return "seed %d, capacity %d: %s returned %r, want %r (after: %s)" % (
                seed, capacity, call, got, want, "; ".join(history[-8:]))
        if c_log != model.log:
            return "seed %d, capacity %d: after %s the evictions reported were %r, want %r (after: %s)" % (
                seed, capacity, call, c_log[-4:], model.log[-4:], "; ".join(history[-8:]))
        if cache.evictions != model.evictions:
            return "seed %d: evictions is %r, want %r after %s" % (seed, cache.evictions, model.evictions, call)
    return None


for seed in range(12):
    try:
        bad = run(seed)
    except Exception as exc:
        bad = "seed %d: %s: %s" % (seed, type(exc).__name__, exc)
    if bad:
        problems.append(bad)

if problems:
    print("\n".join(problems[:6]), file=sys.stderr)
    sys.exit(1)
PY
)"
rc=$?
if [[ $rc -eq 124 ]]; then echo "the check did not finish within 60 seconds" >&2; exit 1; fi
if [[ $rc -ne 0 ]]; then printf '%s\n' "$output" >&2; exit 1; fi
