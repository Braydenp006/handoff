"""Turn raw counter samples into billable usage.

A meter reports a counter that only goes up... except when it does not: the
device reboots, gets swapped for a spare, or misses a reporting window and
sends nothing at all. The counter therefore tees off again from a lower number
and the meter's history has gaps.
"""

from metering.billing import round_units, tier_for


def deltas(samples):
    """The positive increases between consecutive samples, in order.

    A sample that is missing (None) or negative is not a reading: it is skipped
    without touching the previous reading, so the next real reading still
    measures everything used since the last one. A sample below the previous
    one means the counter restarted, and the restart itself is not usage.
    """
    out = []
    previous = None
    for raw in samples:
        if raw is None or raw < 0:
            continue
        if previous is not None and raw > previous:
            out.append(raw - previous)
        if previous is None or raw > previous:
            previous = raw
    return out


def billable_units(samples, free=0):
    """Billable units: the increases, less the free allowance, never below 0."""
    total = sum(deltas(samples)) - free
    return total if total > 0 else 0


def cycle_report(samples, free=0, quantum=1):
    """One billing cycle, in the shape an invoice line needs."""
    units = billable_units(samples, free)
    tier, included = tier_for(units)
    overage = units - included
    return {
        "units": units,
        "tier": tier,
        "overage": overage if overage > 0 else 0,
        "rounded": round_units(units, quantum),
        "deltas": deltas(samples),
    }
