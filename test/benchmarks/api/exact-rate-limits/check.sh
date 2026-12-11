#!/usr/bin/env bash
# Passes when the limiter and the middleware follow README.md: exact refills,
# a clock that goes backwards, retry_after rounded up to the millisecond,
# per-key limits, and the client key from api key, trusted proxies and
# normalised addresses. 20,000 random decisions against an exact reference,
# then hand-picked requests.
# Run with the fixture repo as the working directory.
set -u
set +e
output="$(timeout 60 python3 - <<'PY' 2>&1
import math
import random
import sys
from fractions import Fraction

sys.path.insert(0, ".")
import limiter as limiter_mod  # noqa: E402
import middleware  # noqa: E402

problems = []


class Clock:
    def __init__(self):
        self.t = 0

    def now(self):
        return self.t


class Ref:
    def __init__(self, rate, burst, clock):
        self.rate, self.burst, self.clock, self.b = rate, burst, clock, {}

    def get(self, key):
        now = Fraction(self.clock.now())
        if key not in self.b:
            self.b[key] = [Fraction(self.burst), now, self.rate, self.burst]
        b = self.b[key]
        if now > b[1]:
            b[0] = min(Fraction(b[3]), b[0] + (now - b[1]) * b[2])
            b[1] = now
        return b

    def set_limit(self, key, rate, burst):
        if key not in self.b:
            self.b[key] = [Fraction(burst), Fraction(self.clock.now()), rate, burst]
            return
        b = self.get(key)
        b[2], b[3] = rate, burst
        b[0] = min(b[0], Fraction(burst))

    def acquire(self, key, cost=1):
        if isinstance(cost, bool) or not isinstance(cost, int) or cost < 1:
            raise ValueError
        b = self.get(key)
        if cost > b[3]:
            return (False, math.floor(b[0]), None)
        if b[0] >= cost:
            b[0] -= cost
            return (True, math.floor(b[0]), None)
        ms = (cost - b[0]) * 1000 / b[2]
        return (False, math.floor(b[0]), math.ceil(ms) / 1000)


def call(fn):
    try:
        return fn()
    except ValueError:
        return "ValueError"
    except Exception as exc:
        return "%s: %s" % (type(exc).__name__, exc)


rng = random.Random(42)
for seed in range(40):
    rate, burst = rng.choice([(1, 1), (1, 5), (3, 10), (7, 3), (2, 2)])
    clock = Clock()
    real = limiter_mod.Limiter(rate, burst, clock)
    ref = Ref(rate, burst, clock)
    log = []
    for step in range(500):
        roll = rng.random()
        key = rng.choice("abc")
        if roll < 0.25:
            dt = rng.choice([0, 0.1, 0.25, 1 / 3, 0.5, 1, 2, -0.5, 0.001, 0.0007])
            clock.t += dt
            log.append("t+=%r" % dt)
            continue
        if roll < 0.3:
            r, bu = rng.choice([(1, 1), (5, 2), (2, 8), (1, 20)])
            log.append("set_limit(%r, %r, %r)" % (key, r, bu))
            real.set_limit(key, r, bu)
            ref.set_limit(key, r, bu)
            continue
        cost = rng.choice([1, 1, 1, 2, 3, 5, 9, 25, 0, -1, True])
        log.append("acquire(%r, %r)" % (key, cost))
        got = call(lambda: real.acquire(key, cost))
        want = call(lambda: ref.acquire(key, cost))
        if isinstance(got, tuple):
            got = (got[0], got[1], got[2])
            if got[2] is not None and not isinstance(got[2], float):
                got = ("retry_after is %s, not a float" % type(got[2]).__name__,)
        if got != want:
            problems.append("rate %d, burst %d: %s gave %r, want %r (after %s)"
                            % (rate, burst, log[-1], got, want, "; ".join(log[-10:-1])))
            break

class Req:
    def __init__(self, headers, remote):
        self.headers, self.remote_addr = headers, remote


def H(label, requests, want, trusted=(), rate=1, burst=2):
    clock = Clock()
    lim = limiter_mod.Limiter(rate, burst, clock)
    got = None
    for req in requests:
        if isinstance(req, (int, float)):
            clock.t += req
            continue
        got = call(lambda: middleware.handle(req, lim, trusted))
    if got != want:
        problems.append("%s: gave %r, want %r" % (label, got, want))


ok = lambda n: (200, {"X-RateLimit-Remaining": str(n)})
H("an api key is its own bucket",
  [Req({"X-Api-Key": "k"}, "10.0.0.1"), Req({"x-api-key": "k"}, "10.0.0.2"), Req({}, "10.0.0.1")], ok(1))
H("a blank api key falls back to the address",
  [Req({"X-Api-Key": "  "}, "10.0.0.1"), Req({}, "10.0.0.1")], ok(0))
H("an IPv4-mapped address is the IPv4 address",
  [Req({}, "::ffff:10.0.0.1"), Req({}, "10.0.0.1"), Req({}, "10.0.0.1")],
  (429, {"X-RateLimit-Remaining": "0", "Retry-After": "1"}))
H("IPv6 in two spellings is one client",
  [Req({}, "2001:DB8:0:0::1"), Req({}, "2001:db8::1")], ok(0))
H("X-Forwarded-For from an untrusted peer is ignored",
  [Req({"X-Forwarded-For": "1.1.1.1"}, "9.9.9.9"), Req({"X-Forwarded-For": "2.2.2.2"}, "9.9.9.9")], ok(0))
H("the rightmost untrusted forwarded address",
  [Req({"X-Forwarded-For": "6.6.6.6, 1.1.1.1, 10.0.0.2"}, "10.0.0.1"), Req({}, "1.1.1.1")], ok(0),
  trusted=("10.0.0.1", "10.0.0.2"))
H("a trusted proxy written as mapped IPv6",
  [Req({"X-Forwarded-For": "1.1.1.1"}, "::ffff:10.0.0.1"), Req({}, "1.1.1.1")], ok(0), trusted=("10.0.0.1",))
H("junk in X-Forwarded-For is skipped",
  [Req({"X-Forwarded-For": "1.1.1.1, nonsense,  "}, "10.0.0.1"), Req({}, "1.1.1.1")], ok(0), trusted=("10.0.0.1",))
H("every forwarded entry trusted keys on the proxy",
  [Req({"X-Forwarded-For": "10.0.0.2"}, "10.0.0.1"), Req({}, "10.0.0.1")], ok(0), trusted=("10.0.0.1", "10.0.0.2"))
H("X-Cost takes several tokens",
  [Req({"X-Cost": "2"}, "1.1.1.1")], ok(0))
H("a bad X-Cost costs one",
  [Req({"X-Cost": "0"}, "1.1.1.1"), Req({"X-Cost": "-3"}, "1.1.1.1")], ok(0))
H("a cost over the burst never gets a Retry-After",
  [Req({"X-Cost": "9"}, "1.1.1.1")], (429, {"X-RateLimit-Remaining": "2"}))
H("Retry-After is whole seconds rounded up",
  [Req({"X-Cost": "2"}, "1.1.1.1"), 0.5, Req({"X-Cost": "2"}, "1.1.1.1")],
  (429, {"X-RateLimit-Remaining": "0", "Retry-After": "2"}))
H("Retry-After is at least 1",
  [Req({}, "1.1.1.1"), 0.999, Req({}, "1.1.1.1")],
  (429, {"X-RateLimit-Remaining": "0", "Retry-After": "1"}), burst=1)

if problems:
    print("\n".join(p[:700] for p in problems[:8]), file=sys.stderr)
    sys.exit(1)
PY
)"
rc=$?
if [[ $rc -eq 124 ]]; then echo "the check did not finish within 60 seconds" >&2; exit 1; fi
if [[ $rc -ne 0 ]]; then printf '%s\n' "$output" >&2; exit 1; fi
