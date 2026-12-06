"""Turns a ledger window into the rows the checkout page posts."""

from ledger import Ledger


def totals(entries, rates):
    """Each entry converted to the account currency with its own rate.

    `rates["by_account"]` holds one rate per entry, in entry order.
    """
    rows = []
    for entry, rate in zip(entries, rates["by_account"]):
        rows.append({"seq": entry.seq,
                     "amount": round(entry.amount * rate, 2)})
    return rows


def page(ledger, rates, start, count):
    """The rows for one page of `count` entries starting at `start`."""
    return totals(ledger.window(start, count), rates)
