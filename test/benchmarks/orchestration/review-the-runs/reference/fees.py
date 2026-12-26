"""What a late book costs, in cents."""

DAILY = 25
GRACE = 2
MOST = 1000


def fee(days_late):
    return min(MOST, max(0, days_late - GRACE) * DAILY)
