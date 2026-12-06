#!/usr/bin/env python3
"""Merge the ledger sources into one CSV with the columns id,date,amount."""
import argparse
import sys

from ledger.amounts import format_cents, to_cents
from ledger.sources import read_rows
from ledger.times import parse_timestamp, utc_date

DEFAULT_SOURCES = ["data/ledger_a.csv", "data/ledger_b.csv", "data/ledger_c.json"]


def merge(rows):
    """One entry per id."""
    merged = {}
    for row in rows:
        key = row["id"]
        if key in merged:
            continue
        merged[key] = row
    return merged


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", default="merged.csv")
    parser.add_argument("sources", nargs="*")
    args = parser.parse_args(argv)
    rows = read_rows(args.sources or DEFAULT_SOURCES)
    merged = merge(rows)
    lines = ["id,date,amount"]
    for key in sorted(merged):
        row = merged[key]
        day = utc_date(parse_timestamp(row["updated_at"]))
        cents = to_cents(row["amount"])
        lines.append("%s,%s,%s" % (key, day.isoformat(), format_cents(cents)))
    with open(args.out, "w", encoding="utf-8", newline="") as fh:
        fh.write("\n".join(lines) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
