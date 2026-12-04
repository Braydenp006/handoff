"""Shipping quotes. Small parcels (<= 1 kg) cost a flat $6."""

BASE_RATE = 6.0
HEAVY_RATE = 12.0


def quote(grams):
    if grams <= 1000:
        return BASE_RATE
    return 12.0
