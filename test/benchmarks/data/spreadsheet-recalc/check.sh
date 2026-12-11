#!/usr/bin/env bash
# Passes when sheet.py follows README.md exactly: values, types and display text
# for hand-picked formulas and for 1,500 random sheets (built and edited step by
# step, read in between) compared with a reference engine, bad names rejected,
# and 30,000-cell chains and cycles read fast with Python's default recursion
# limit. The cases and their answers come from reference/ beside this script, in
# a process of their own; the engine under test never sees them before it runs.
# Run with the fixture repo as the working directory.
set -u
set +e
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
seed="${SHEET_SEED:-20261211}"
if ! timeout 300 python3 -I "$here/reference/gen.py" "$here/reference" "$seed" >"$work/cases.json" 2>"$work/gen.err"; then
  echo "FAIL: the reference could not build the cases:"
  cat "$work/gen.err"
  exit 1
fi
output="$(timeout 900 python3 -I -W ignore - "$work/cases.json" <<'PY' 2>&1
import json
import os
import signal
import sys
import time

sys.path.insert(0, os.getcwd())
sys.setrecursionlimit(1000)
from fractions import Fraction  # noqa: E402

from errors import BadName, SheetError  # noqa: E402
import sheet as sheet_module  # noqa: E402

problems = []


def encode(v):
    if v is None:
        return ["empty"]
    if type(v) is bool:
        return ["bool", v]
    if type(v) is Fraction:
        return ["num", "%d/%d" % (v.numerator, v.denominator)]
    if isinstance(v, SheetError):
        return ["err", v.code]
    if type(v) is str:
        return ["text", v]
    return ["unexpected %s" % type(v).__name__, repr(v)[:60]]


def replay(label, ops, limit=3):
    s = sheet_module.Sheet()
    done = []
    for op in ops:
        try:
            if op[0] == "set":
                s.set(op[1], op[2])
                done.append("set(%r, %r)" % (op[1], op[2]))
                continue
            got = encode(s.value(op[1]))
            shown = s.display(op[1])
        except Exception as exc:  # noqa: BLE001
            got, shown = ["raised", "%s: %s" % (type(exc).__name__, exc)], None
        if got != op[2] or shown != op[3]:
            problems.append("%s: after %s\n      value(%r) gave %r / display %r, want %r / %r"
                            % (label, "; ".join(done[-8:]), op[1], got, shown, op[2], op[3]))
            return len(problems) < limit + 40
    return True


data = json.load(open(sys.argv[1]))


class Slow(Exception):
    pass


def alarm(_sig, _frame):
    raise Slow()


signal.signal(signal.SIGALRM, alarm)
signal.alarm(60)
try:
    for i, ops in enumerate(data["hand"]):
        replay("hand-picked %d" % i, ops)
    hand_bad = len(problems)
    for i, ops in enumerate(data["random"]):
        if not replay("random sheet %d" % i, ops) or len(problems) > hand_bad + 25:
            break
except Slow:
    problems.append("the hand-picked and random sheets took over 60 seconds")
signal.alarm(0)

for bad in ["A0", "a01", "AAA1", "A10000", "1A", "", " A1", "A1 ", "A-1", "A1.0", "ZZZ1"]:
    for fn in ("set", "value", "display"):
        s = sheet_module.Sheet()
        try:
            if fn == "set":
                s.set(bad, "1")
            else:
                getattr(s, fn)(bad)
            problems.append("%s(%r) did not raise BadName" % (fn, bad))
        except BadName:
            pass
        except Exception as exc:  # noqa: BLE001
            problems.append("%s(%r) raised %s, want BadName" % (fn, bad, type(exc).__name__))
for good in ["zz9999", "Ab12", "a1"]:
    try:
        sheet_module.Sheet().value(good)
    except Exception as exc:  # noqa: BLE001
        problems.append("value(%r) raised %s" % (good, type(exc).__name__))


def nm(i):
    c, r = divmod(i, 9999)
    col = chr(65 + c) if c < 26 else chr(64 + c // 26) + chr(65 + c % 26)
    return "%s%d" % (col, r + 1)


def timed(label, seconds, fn):
    signal.alarm(seconds)
    t = time.time()
    try:
        fn()
    except Slow:
        problems.append("%s: over %d seconds" % (label, seconds))
    except RecursionError:
        problems.append("%s: RecursionError (Python's default recursion limit is in force)" % label)
    except Exception as exc:  # noqa: BLE001
        problems.append("%s: raised %s: %s" % (label, type(exc).__name__, exc))
    finally:
        signal.alarm(0)
    return time.time() - t


N = 30000
s = sheet_module.Sheet()


def build_chain():
    s.set(nm(0), "1")
    for i in range(1, N):
        s.set(nm(i), "=%s+1" % nm(i - 1))


def read_chain():
    if s.display(nm(N - 1)) != "30000":
        problems.append("a 30,000-cell chain: the last cell shows %r, want '30000'" % s.display(nm(N - 1)))


timed("setting a 30,000-cell chain", 20, build_chain)
timed("reading the end of a 30,000-cell chain", 10, read_chain)


def unrelated():
    for k in range(3000):
        s.set("ZZ%d" % (k + 1), str(k))
        s.display(nm(N - 1))
        s.display(nm(N // 2))


timed("3,000 edits outside the chain, each followed by two reads (nothing to redo)", 5, unrelated)


def head_change():
    s.set(nm(0), "=ZZ1+5")
    s.set("ZZ1", "'x")
    if s.display(nm(N - 1)) != "#VALUE!":
        problems.append("after the chain's head became =ZZ1+5 with ZZ1 text, the end shows %r, want '#VALUE!'" % s.display(nm(N - 1)))
    s.set("ZZ1", "2")
    if s.display(nm(N - 1)) != "30006":
        problems.append("after ZZ1 became 2 the chain's end shows %r, want '30006'" % s.display(nm(N - 1)))


timed("editing the chain's head and reading its end twice", 10, head_change)


def make_cycle():
    s.set(nm(0), "=%s*2" % nm(N - 1))
    for i in (0, 1, N // 2, N - 1):
        if s.display(nm(i)) != "#CYCLE!":
            problems.append("a 30,000-cell cycle: %s shows %r, want '#CYCLE!'" % (nm(i), s.display(nm(i))))
            break
    s.set("ZY1", "=IFERROR(%s,\"caught\")" % nm(N // 3))
    if s.display("ZY1") != "caught":
        problems.append("IFERROR over a cell in a 30,000-cell cycle shows %r, want 'caught'" % s.display("ZY1"))
    s.set(nm(0), "-3")
    if s.display(nm(N - 1)) != "29996":
        problems.append("after the cycle was broken the end shows %r, want '29996'" % s.display(nm(N - 1)))


timed("closing the chain into a cycle and breaking it again", 15, make_cycle)

r = sheet_module.Sheet()


def ranges():
    for i in range(10000):
        r.set(nm(i), str(i % 7))
    r.set("ZZ1", "=SUM(A1:A9999,B1)")
    r.set("ZZ2", "=ZZ1/2")
    total = sum(i % 7 for i in range(10000))
    if r.display("ZZ2") != str(Fraction(total, 2)).replace("/2", ".5") and r.display("ZZ2") != str(total // 2):
        problems.append("SUM over 10,000 cells: ZZ2 shows %r" % r.display("ZZ2"))
    for k in range(40):
        r.set(nm(k * 211), "10")
        r.display("ZZ2")
        r.display("ZZ1")


timed("40 edits inside a 10,000-cell SUM, each followed by reads", 8, ranges)

if problems:
    print("%d problem(s):" % len(problems))
    for p in problems[:30]:
        print("  - " + p)
    sys.exit(1)
print("all good")
PY
)"
rc=$?
if [[ "$rc" -eq 0 ]]; then
  echo "PASS: the sheet follows the contract on every case"
  exit 0
fi
if [[ "$rc" -eq 124 ]]; then echo "FAIL: the check ran over 15 minutes"; fi
echo "FAIL:"
printf '%s\n' "$output" | head -80
exit 1
