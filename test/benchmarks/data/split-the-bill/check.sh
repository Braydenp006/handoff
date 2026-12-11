#!/usr/bin/env bash
# Passes when currency.py, allocate.py and invoice.py follow README.md exactly:
# minor units per currency, largest-remainder splits (negative totals and zero
# weights included), half-to-even rounding once per line and once for tax.
# Hand-picked cases first, then 600 random invoices against an exact reference.
# Run with the fixture repo as the working directory.
set -u
set +e
output="$(timeout 60 python3 - <<'PY' 2>&1
import random
import sys
from decimal import Decimal
from fractions import Fraction

sys.path.insert(0, ".")
import allocate as alloc_mod  # noqa: E402
import currency  # noqa: E402
import invoice  # noqa: E402

problems = []
PLACES = {"USD": 2, "EUR": 2, "CAD": 2, "JPY": 0, "CLP": 0, "KWD": 3, "BHD": 3}


def expect(label, fn, want):
    try:
        got = fn()
    except ValueError:
        got = ValueError
    except Exception as exc:
        problems.append("%s raised %s: %s" % (label, type(exc).__name__, exc))
        return
    if got != want or type(got) is not type(want):
        problems.append("%s gave %r, want %r" % (label, got, want))


def half_even(q):
    floor = q.numerator // q.denominator
    rest = q - floor
    if rest > Fraction(1, 2) or (rest == Fraction(1, 2) and floor % 2 == 1):
        return floor + 1
    return floor


def ref_allocate(total, weights):
    ws = [Fraction(w) for w in weights]
    amount, whole = abs(total), sum(ws)
    exact = [amount * w / whole for w in ws]
    parts = [e.numerator // e.denominator for e in exact]
    order = sorted(range(len(ws)), key=lambda i: (-(exact[i] - parts[i]), i))
    for i in order[: amount - sum(parts)]:
        parts[i] += 1
    return [-p if total < 0 else p for p in parts]


def ref_build(lines, code, discount, tax, payers):
    scale = 10 ** PLACES[code]
    d, t = Fraction(Decimal(discount)), Fraction(Decimal(tax))
    nets = [half_even(q * Fraction(Decimal(price)) * (100 - d) / 100 * scale) for _, q, price in lines]
    subtotal = sum(nets)
    tax_minor = half_even(Fraction(subtotal) * t / 100)
    total = subtotal + tax_minor
    return {"lines": nets, "subtotal": subtotal, "tax": tax_minor, "total": total,
            "shares": ref_allocate(total, payers)}


# currency.py
expect('to_minor("12.34", "USD")', lambda: currency.to_minor("12.34", "USD"), 1234)
expect('to_minor("100.00", "JPY")', lambda: currency.to_minor("100.00", "JPY"), 100)
expect('to_minor("1.5", "JPY")', lambda: currency.to_minor("1.5", "JPY"), ValueError)
expect('to_minor("0.001", "USD")', lambda: currency.to_minor("0.001", "USD"), ValueError)
expect('to_minor("0.0010", "KWD")', lambda: currency.to_minor("0.0010", "KWD"), 1)
expect('to_minor("-0.50", "USD")', lambda: currency.to_minor("-0.50", "USD"), -50)
expect('to_minor("2", "BHD")', lambda: currency.to_minor("2", "BHD"), 2000)
expect('to_minor(Decimal("7"), "CLP")', lambda: currency.to_minor(Decimal("7"), "CLP"), 7)
expect('to_minor("1", "GBP")', lambda: currency.to_minor("1", "GBP"), ValueError)
expect('to_minor("abc", "USD")', lambda: currency.to_minor("abc", "USD"), ValueError)
expect('str(from_minor(1230, "USD"))', lambda: str(currency.from_minor(1230, "USD")), "12.30")
expect('str(from_minor(5, "JPY"))', lambda: str(currency.from_minor(5, "JPY")), "5")
expect('str(from_minor(-5, "KWD"))', lambda: str(currency.from_minor(-5, "KWD")), "-0.005")

# allocate.py
A = alloc_mod.allocate
for total, weights in ((100, [1, 1, 1]), (-100, [1, 1, 1]), (5, [0, 1, 1]), (10, [1, 2, 3, 4]),
                       (7, [3, 3, 3]), (1, [0, 0, 1]), (3, [Decimal("0.5"), Decimal("1.5")]),
                       (0, [1, 2]), (2, [1, 1, 1, 1]), (101, [3, 7]), (-7, [2, 1, 0, 1]),
                       (1000, [1, 3]), (17, [5, 5, 4, 4])):
    expect("allocate(%r, %r)" % (total, weights), lambda: A(total, weights), ref_allocate(total, weights))
expect("allocate(5, [0, 0])", lambda: A(5, [0, 0]), ValueError)
expect("allocate(5, [-1, 2])", lambda: A(5, [-1, 2]), ValueError)
expect("allocate(5, [])", lambda: A(5, []), ValueError)

# invoice.py, picked by hand
B = invoice.build
expect('half even on 12.5 cents', lambda: B([("a", 1, "0.125")], "USD")["lines"], [12])
expect('half even on 13.5 cents', lambda: B([("a", 1, "0.135")], "USD")["lines"], [14])
expect('discount before rounding', lambda: B([("a", 1, "0.25")], "USD", discount_percent="10")["lines"], [22])
expect('tax on the subtotal, not per line',
       lambda: B([("a", 1, "0.05"), ("b", 1, "0.05")], "USD", tax_percent="5")["tax"], 0)
expect('tax on the subtotal, rounded once',
       lambda: B([("a", 1, "0.05"), ("b", 1, "0.05"), ("c", 1, "0.05")], "USD", tax_percent="10")["tax"], 2)
expect('yen invoice', lambda: B([("x", 3, "333")], "JPY", tax_percent="8", payers=(1, 1, 1)),
       {"lines": [999], "subtotal": 999, "tax": 80, "total": 1079, "shares": [360, 360, 359]})
expect('dinar invoice', lambda: B([("x", 7, "1.2345")], "KWD", discount_percent="12.5")["lines"],
       [ref_build([("x", 7, "1.2345")], "KWD", "12.5", "0", (1,))["lines"][0]])
expect('a 100% discount', lambda: B([("x", 2, "9.99")], "EUR", discount_percent="100")["total"], 0)
expect('discount over 100', lambda: B([("x", 1, "1")], "USD", discount_percent="101"), ValueError)
expect('negative tax', lambda: B([("x", 1, "1")], "USD", tax_percent="-1"), ValueError)
expect('quantity 0', lambda: B([("x", 0, "1")], "USD"), ValueError)
expect('unknown currency', lambda: B([("x", 1, "1")], "XYZ"), ValueError)

# 600 random invoices
rng = random.Random(20261211)
for n in range(600):
    code = rng.choice(sorted(PLACES))
    lines = []
    for _ in range(rng.randint(1, 5)):
        digits = rng.randint(0, PLACES[code] + 2)
        cents = rng.randint(1, 10 ** (digits + 3))
        price = str(Decimal(cents).scaleb(-digits))
        lines.append(("item", rng.randint(1, 12), price))
    discount = rng.choice(["0", "10", "12.5", "33", "50", "100", "2.75"])
    tax = rng.choice(["0", "5", "13", "8.875", "20", "15.5"])
    payers = [rng.choice([0, 1, 1, 2, 3, 5]) for _ in range(rng.randint(1, 5))]
    if not any(payers):
        payers[0] = 1
    if rng.random() < 0.2:
        payers = [Decimal(p) / 4 for p in payers]
    want = ref_build(lines, code, discount, tax, payers)
    expect("build(%r, %r, discount_percent=%r, tax_percent=%r, payers=%r)"
           % (lines, code, discount, tax, payers),
           lambda: B(lines, code, discount_percent=discount, tax_percent=tax, payers=tuple(payers)), want)
    if len(problems) > 12:
        break

if problems:
    print("\n".join(problems[:12]), file=sys.stderr)
    sys.exit(1)
PY
)"
rc=$?
if [[ $rc -eq 124 ]]; then echo "the check did not finish within 60 seconds" >&2; exit 1; fi
if [[ $rc -ne 0 ]]; then printf '%s\n' "$output" >&2; exit 1; fi
