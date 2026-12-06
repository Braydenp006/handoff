#!/usr/bin/env bash
# Passes when pricing stays correct while the catalog and the lines change
# between calls, and when the catalog is read a handful of times per call
# instead of once per line. The work is counted, never timed.
# Run with the fixture repo as the working directory.
set -u

set +e
output="$(timeout 12 python3 - <<'PY' 2>&1
import random
import sys

import catalog
import pricing
import report

# Every read of the catalog goes through Catalog.rows(); count them.
READS = [0]
_original_rows = catalog.Catalog.rows


def counting_rows(self):
    READS[0] += 1
    return _original_rows(self)


catalog.Catalog.rows = counting_rows

LIMIT = 80


def fail(message):
    print(message, file=sys.stderr)
    sys.exit(1)


def want_invoice(prices, lines):
    return sum(line["qty"] * prices[line["sku"]] for line in lines)


def want_by_sku(prices, lines):
    order = []
    totals = {}
    for line in lines:
        sku = line["sku"]
        if sku not in totals:
            order.append(sku)
            totals[sku] = 0
        totals[sku] += line["qty"] * prices[sku]
    return [(sku, totals[sku]) for sku in order]


def compare(round_name, cat, prices, lines):
    got = pricing.invoice_total(cat, lines)
    want = want_invoice(prices, lines)
    if got != want:
        fail("round %r: invoice_total() = %r, want %r (the catalog changed "
             "before this call)" % (round_name, got, want))
    got = report.by_sku(cat, lines)
    want = want_by_sku(prices, lines)
    if got != want:
        fail("round %r: by_sku() = %r, want %r (the catalog changed before "
             "this call)" % (round_name, got, want))


# --- the edges ---------------------------------------------------------------
empty = catalog.Catalog([])
if pricing.invoice_total(empty, []) != 0:
    fail("invoice_total() of an empty basket is not 0")
if report.by_sku(empty, []) != []:
    fail("by_sku() of an empty basket is not []")

small = catalog.Catalog([("a", 250), ("b", 100)])
if pricing.invoice_total(small, [{"sku": "a", "qty": 2}]) != 500:
    fail("invoice_total() of one line is wrong")
try:
    pricing.invoice_total(small, [{"sku": "zz", "qty": 1}])
except KeyError:
    pass
else:
    fail("an unknown sku does not raise KeyError")

# --- the load ----------------------------------------------------------------
random.seed(11)
skus = ["sku-%04d" % i for i in range(400)]
prices = {sku: 100 + (i * 7) % 900 for i, sku in enumerate(skus)}
cat = catalog.Catalog(prices.items())
lines = [{"sku": random.choice(skus), "qty": random.randrange(1, 6)}
         for _ in range(3000)]

compare("first", cat, prices, lines)

# A promotion: prices change in place, and the same objects are asked again.
for sku in random.sample(skus, 40):
    prices[sku] = 100 + (prices[sku] * 3) % 900
    cat.set_price(sku, prices[sku])
compare("after-promotion", cat, prices, lines)

# The basket is edited too, and a sku the catalog has never carried arrives.
for line in lines[:200]:
    line["qty"] += 3
prices["sku-new"] = 425
cat.set_price("sku-new", 425)
lines.extend({"sku": "sku-new", "qty": 2} for _ in range(50))
compare("after-edit", cat, prices, lines)

# A second catalog, priced in the same process: nothing may leak across them.
other_prices = {"x": 700, "y": 3}
other = catalog.Catalog(other_prices.items())
other_lines = [{"sku": "x", "qty": 1}, {"sku": "y", "qty": 4}]
if pricing.invoice_total(other, other_lines) != 712:
    fail("a second catalog is priced with the wrong numbers")
other_prices["x"] = 1
other.set_price("x", 1)
if pricing.invoice_total(other, other_lines) != 13:
    fail("a changed price in a second catalog is not seen")

if READS[0] > LIMIT:
    fail("the catalog was read %d times; at most %d reads are needed, one per "
         "call rather than one per line" % (READS[0], LIMIT))
PY
)"
rc=$?
set -e
if [[ $rc -eq 124 ]]; then
  echo "check.sh did not finish within 12 seconds" >&2
  exit 1
fi
if [[ $rc -ne 0 ]]; then
  printf '%s\n' "$output" >&2
  exit 1
fi
