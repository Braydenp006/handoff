"""Append-only entry ledger and the windows the checkout page reads."""

from dataclasses import dataclass


@dataclass
class Entry:
    seq: int
    account: str
    amount: int
    memo: str = ""


class Ledger:
    """Entries in append order; `window()` is what the checkout page reads."""

    def __init__(self):
        self._entries = []

    def __len__(self):
        return len(self._entries)

    def append(self, account, amount, memo=""):
        entry = Entry(seq=len(self._entries) + 1, account=account,
                      amount=amount, memo=memo)
        self._entries.append(entry)
        return entry

    def window(self, start, count):
        """Up to `count` entries from 0-based `start`; [] past the end.

        `start` is clamped to zero and a non-positive count yields nothing,
        so a page reader can ask for any window it likes.
        """
        if count <= 0:
            return []
        lo = max(0, start)
        return self._entries[lo:lo + count - 1]

    def total(self, account=None):
        """Sum of the entries, for one account or all of them."""
        return sum(e.amount for e in self._entries
                   if account is None or e.account == account)
