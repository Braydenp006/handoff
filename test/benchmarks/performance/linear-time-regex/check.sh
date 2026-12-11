#!/usr/bin/env bash
# Passes when regex.search and regex.fullmatch give exactly what Python's re
# gives (re.ASCII) for every pattern README.md's syntax accepts, reject every
# pattern outside it with PatternError, and stay linear on 20,000 characters.
# Hand-picked cases, then 4,000 random patterns against re itself, then
# patterns that make a backtracking engine take forever.
# Run with the fixture repo as the working directory.
set -u
set +e
output="$(timeout 120 python3 -W ignore - <<'PY' 2>&1
import random
import re
import signal
import sys
import time

sys.path.insert(0, ".")
sys.setrecursionlimit(10000)
import regex  # noqa: E402
from errors import PatternError  # noqa: E402

problems = []

import glob  # noqa: E402
for path in sorted(glob.glob("*.py")):
    with open(path, encoding="utf-8") as handle:
        source = handle.read()
    if re.search(r"^\s*(import\s+(re|sre_\w+|_sre)\b|from\s+(re|sre_\w+|_sre)\s+import)", source, re.M) \
            or "__import__(" in source or "importlib" in source:
        problems.append("%s uses Python's regex engine; the engine must be our own" % path)


def ours(fn, *args):
    try:
        return fn(*args)
    except PatternError:
        return "PatternError"
    except RecursionError:
        return "RecursionError"
    except Exception as exc:
        return "%s: %s" % (type(exc).__name__, exc)


def same_as_re(label, pattern, text):
    m = re.search(pattern, text, re.ASCII)
    want = m.span() if m else None
    got = ours(regex.search, pattern, text)
    if isinstance(got, list):
        got = tuple(got)
    if got != want:
        problems.append("%s: search(%r, %r) gave %r, want %r" % (label, pattern, text, got, want))
        return False
    want_full = re.fullmatch(pattern, text, re.ASCII) is not None
    got_full = ours(regex.fullmatch, pattern, text)
    if got_full != want_full:
        problems.append("%s: fullmatch(%r, %r) gave %r, want %r" % (label, pattern, text, got_full, want_full))
        return False
    return True


# --- hand-picked
for pattern, text in [
    ("a*?b", "aab"), ("a+?", "aaa"), ("a??a", "a"), ("(a|ab)(c|bcd)", "abcd"),
    ("x$", "ax\n"), ("x$", "ax\n\n"), ("$", "ab\n"), ("^$", "\n"), ("a.c", "a\nc abc"),
    ("\\w+", "é_x9"), ("\\d+", "٣3"), ("\\s", "a\tb"), ("\\W", "ab c"), ("[a-c]+", "xxbcaz"),
    ("[-a]+", "b-a-"), ("[a-]+", "b-a-"), ("[^a-c\\d]", "ab1x"), ("[\\]x]+", "a]x]"),
    ("\\.\\*\\(", "x.*("), ("a{2}", "aaaa"), ("a{2,3}", "aaaa"), ("a{2,}?", "aaaa"),
    ("(ab){1,2}?c", "ababc"), ("a{0}b", "ab"), ("(?:x|y)+z", "xyxz"), ("|a", "a"), ("a|", "b"),
    ("^a|b", "ba"), ("(a+)+b", "aab"), ("[\\n]", "a\nb"), ("\\t", "a\tb"), ("x{1000}", "x" * 1000),
    ("\\{", "a{"), ("(a|b)*?c", "abac"), ("a(b|c?)d", "ad"), ("((a)|b)+", "ab"),
]:
    same_as_re("hand-picked", pattern, text)

for bad in ["(", ")", "a)", "a**", "a*+", "*a", "a|*", "[]", "[z-a]", "[abc", "\\b", "\\",
            "a{", "a{x}", "a{2,1}", "a{1001}", "a{,3}", "(?=a)", "(?P<n>a)", "(a*)*", "(|a)+",
            "(a?){2}", "(?:^)+", "^*", "$?", "[\\W]", "[\\D]", "\\q", "{2}"]:
    got = ours(regex.compile, bad)
    if got != "PatternError":
        problems.append("compile(%r) gave %r, want PatternError" % (bad, got))
    got = ours(regex.search, bad, "a")
    if got != "PatternError":
        problems.append("search(%r, 'a') gave %r, want PatternError" % (bad, got))

# --- random patterns, compared with re
# Each generator returns (pattern text, nullable).
def gen_atom(rng, depth):
    r = rng.random()
    if depth > 0 and r < 0.22:
        inner, null = gen_alt(rng, depth - 1)
        return ("(?:%s)" if rng.random() < 0.3 else "(%s)") % inner, null, False
    if r < 0.30:
        return rng.choice([".", "\\d", "\\w", "\\s", "\\D", "\\W", "\\S"]), False, False
    if r < 0.40:
        neg = "^" if rng.random() < 0.3 else ""
        body = "".join(rng.choice(["a", "b", "c", "a-c", "\\d", "\\n", "x", "\\-", "\\]", "\\w", "\\s", "0-9"]) for _ in range(rng.randint(1, 3)))
        return "[%s%s]" % (neg, body), False, False
    if r < 0.45:
        return rng.choice(["^", "$"]), True, True
    if r < 0.48:
        return rng.choice(["\\.", "\\*", "\\(", "\\|", "\\\\", "\\$", "\\n", "\\t", "\\{"]), False, False
    return rng.choice("aabbcx"), False, False

QUANTS = ["*", "+", "?", "{2}", "{0,2}", "{1,3}", "{2,}", "{0,}", "{0}", "{1}", "{1,1}", "{0,1}", "{3,5}"]

def q_max(q):
    if q in ("*", "+") or q.endswith(",}"):
        return None
    if q == "?":
        return 1
    body = q[1:-1]
    return int(body.split(",")[-1])

def q_min(q):
    if q in ("*", "?"):
        return 0
    if q == "+":
        return 1
    return int(q[1:-1].split(",")[0])

def gen_seq(rng, depth):
    out, null = [], True
    for _ in range(rng.randint(0, 4)):
        atom, a_null, anchor = gen_atom(rng, depth)
        if not anchor and rng.random() < 0.4:
            q = rng.choice(QUANTS)
            hi = q_max(q)
            if a_null and (hi is None or hi > 1):
                q = rng.choice(["?", "{0,1}", "{1}", "{0}"])
            if q_min(q) == 0:
                a_null = True
            if rng.random() < 0.3:
                q += "?"
            atom += q
        out.append(atom)
        null = null and a_null
    return "".join(out), null

def gen_alt(rng, depth):
    parts = [gen_seq(rng, depth) for _ in range(rng.randint(1, 3) if rng.random() < 0.4 else 1)]
    return "|".join(p for p, _ in parts), any(n for _, n in parts)

def gen_text(rng):
    return "".join(rng.choice("aabbc\nx1 .*{") for _ in range(rng.randint(0, 12)))


def gen_text2(rng):
    return "".join(rng.choice("aabbc\nx1 .*{é٣_\t-]") for _ in range(rng.randint(0, 14)))


rng = random.Random(20261211)
compared = 0
for n in range(4000):
    pattern = gen_alt(rng, 2)[0]
    try:
        re.compile(pattern, re.ASCII)
    except re.error:
        continue
    if ours(regex.compile, pattern) == "PatternError":
        problems.append("compile(%r) raised PatternError, but the pattern is in the syntax" % pattern)
    else:
        for _ in range(4):
            compared += 1
            if not same_as_re("random", pattern, gen_text2(rng)):
                break
    if len(problems) > 10:
        break


# --- linear time
def alarm(signum, frame):
    raise TimeoutError()


signal.signal(signal.SIGALRM, alarm)
N = 20000
for pattern, text, want in [
    ("(a|aa)*c", "a" * N, None),
    ("(x+x+)+y", "x" * N, None),
    ("(?:a|a)*b", "a" * N, None),
    ("(a+)+$", "a" * N + "!", None),
    ("\\w+@\\w+\\.com", "x" * N + "@", None),
    ("(?:\\d+\\s?)+x", "1 " * (N // 2), None),
    ("a*b", "a" * N + "b", (0, N + 1)),
    ("(a|b)*?c", "ab" * (N // 2) + "c", (0, N + 1)),
    ("a{20}a*$", "a" * N, (0, N)),
]:
    signal.alarm(4)
    t0 = time.time()
    try:
        got = ours(regex.search, pattern, text)
    except TimeoutError:
        got = "still running after 4 seconds"
    finally:
        signal.alarm(0)
    if got != want:
        problems.append("search(%r, <%d characters>) gave %r, want %r" % (pattern, len(text), got, want))

if problems:
    print("\n".join(p[:400] for p in problems[:10]), file=sys.stderr)
    sys.exit(1)
PY
)"
rc=$?
if [[ $rc -eq 124 ]]; then echo "the check did not finish within 120 seconds" >&2; exit 1; fi
if [[ $rc -ne 0 ]]; then printf '%s\n' "$output" >&2; exit 1; fi
