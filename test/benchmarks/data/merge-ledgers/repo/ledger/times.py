"""Timestamps: the ledgers write the same moment in different zones."""
from datetime import datetime


def parse_timestamp(text):
    """Read a ledger timestamp: 2026-03-01T09:15:00Z or ...+02:00."""
    raw = text.strip().replace("Z", "+00:00")
    return datetime.fromisoformat(raw).replace(tzinfo=None)


def utc_date(ts):
    """The calendar day the entry belongs to."""
    return ts.date()
