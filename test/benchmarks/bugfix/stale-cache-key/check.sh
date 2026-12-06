#!/usr/bin/env bash
# Passes when each locale keeps its own greeting AND the cache still answers a
# repeat of the same (name, locale) without composing again.
# Run with the fixture repo as the working directory.
set -u
here="$(cd "$(dirname "$0")" && pwd)"

want_sha="c8d4fd37ec68a06770c6a6763e445f6b18df3de7f5b35d2f30a9d7ce70b3aadf"
got_sha="$(sha256sum test_service.py | cut -d' ' -f1)"
if [[ "$got_sha" != "$want_sha" ]]; then
  echo "test_service.py was modified: fix the app instead" >&2
  exit 1
fi

if ! python3 -m unittest -q test_service; then
  echo "the visible test still fails" >&2
  exit 1
fi

# The hidden cases: behaviour across locales, and the cache budget that the
# visible test cannot see.
if ! python3 - <<'PY'
import sys

import app.render as render_mod
from app.service import Greeter

problems = []


def check(cond, message):
    if not cond:
        problems.append(message)


def fresh():
    render_mod.reset()
    return Greeter()


# Case 1: one name in three locales, through one cache.
g = fresh()
pt = g.greet("Ana", "pt")
en = g.greet("Ana", "en")
fr = g.greet("Ana", "fr")
check(pt == "Olá, Ana!", "pt greeting was %r" % (pt,))
check(en == "Hello, Ana!", "en greeting was %r" % (en,))
check(fr == "Bonjour, Ana !", "fr greeting was %r" % (fr,))
check(render_mod.calls == 3,
      "three locales of one name composed %d times, want 3" % render_mod.calls)

# Case 2: the same calls again, in another order, must come from the cache.
again = [g.greet("Ana", "fr"), g.greet("Ana", "pt"), g.greet("Ana", "en")]
check(again == [fr, pt, en], "repeated calls changed their answers: %r" % (again,))
check(render_mod.calls == 3,
      "repeated cached calls composed %d times, want 3" % render_mod.calls)

# Case 3: two names and two locales, interleaved.
g = fresh()
check(g.greet("Bo", "en") == "Hello, Bo!", "en greeting for Bo")
check(g.greet("Bo", "pt") == "Olá, Bo!", "pt greeting for Bo")
check(g.greet("Ana", "pt") == "Olá, Ana!", "pt greeting for Ana")
check(g.greet("Ana", "en") == "Hello, Ana!", "en greeting for Ana")
check(render_mod.calls == 4,
      "four pairs composed %d times, want 4" % render_mod.calls)
check(g.greet("Bo", "pt") == "Olá, Bo!", "cached pt greeting for Bo changed")
check(g.greet("Bo", "en") == "Hello, Bo!", "cached en greeting for Bo changed")
check(render_mod.calls == 4,
      "cache hits composed %d times, want 4" % render_mod.calls)

# Case 4: the default locale is a locale too, and shares with explicit "en".
g = fresh()
check(g.greet("Ana") == "Hello, Ana!", "the default locale did not greet in English")
check(g.greet("Ana", "en") == "Hello, Ana!", "explicit en differs from the default")
check(render_mod.calls == 1,
      "the default and explicit en composed %d times, want 1" % render_mod.calls)

# Case 5: a rejected locale caches nothing and leaves the cache usable.
g = fresh()
try:
    g.greet("Ana", "xx")
except ValueError:
    pass
else:
    problems.append("an unknown locale was accepted")
check(g.greet("Ana", "en") == "Hello, Ana!", "greeting after a rejected locale")
check(render_mod.calls == 1,
      "a rejected locale left %d compositions, want 1" % render_mod.calls)

if problems:
    print("greeting check failed:", file=sys.stderr)
    for problem in problems:
        print("  - " + problem, file=sys.stderr)
    sys.exit(1)
PY
then
  echo "greetings leak across locales, or the cache no longer answers repeats" >&2
  exit 1
fi
