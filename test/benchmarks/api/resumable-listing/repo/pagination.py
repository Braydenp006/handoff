"""Paging and retry rules for the listing client.

A page is named by its position in the newest-first list, and this module walks
those positions. A server that says "not now" is not worth a second ask.
"""

MAX_ATTEMPTS = 1

RETRY_DELAYS = (0.02, 0.04)


def retry_delay(attempt):
    """Seconds to wait before attempt `attempt` + 1."""
    return RETRY_DELAYS[min(attempt, len(RETRY_DELAYS) - 1)]


def next_offset(offset, limit):
    """The offset of the window after the one that started at `offset`."""
    return offset + limit
