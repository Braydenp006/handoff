"""The audit hook: the one place that records that work happened.

Everything that has to leave a trace calls `hook`; the rows are
`(event, sorted fields)` pairs, which is what the reporter and the state journal
both read.
"""

_ROWS = []


def hook(event, **fields):
    """Record one event and return how many rows there are now."""
    _ROWS.append((event, tuple(sorted(fields.items()))))
    return len(_ROWS)


def rows():
    """A copy of the audit trail."""
    return list(_ROWS)


def reset():
    """Forget every row; used by the tests and by the probe."""
    del _ROWS[:]
