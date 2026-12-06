"""The price table, and the rounding an invoice line needs.

Tiers are ordered by their floor. A meter that reaches a floor sits in that
tier, so a reading of exactly 5000 units is already in "flow", not "spark".
"""

# (floor, tier name, units included in the tier)
TIERS = (
    (0, "spark", 0),
    (5_000, "flow", 2_500),
    (50_000, "scale", 40_000),
)


def tier_for(units):
    """Return (tier name, included units) for a billable quantity."""
    name, included = TIERS[0][1], TIERS[0][2]
    for floor, tier_name, tier_included in TIERS:
        if units >= floor:
            name, included = tier_name, tier_included
    return name, included


def round_units(units, quantum=1):
    """Round `units` up to a whole number of `quantum` blocks.

    Customers are only ever billed for whole blocks, and a quantity that is
    already a whole number of blocks is left alone.
    """
    if quantum <= 0:
        raise ValueError("quantum must be positive")
    return ((units + quantum - 1) // quantum) * quantum
