"""What a late book costs, in cents."""

DAILY = 25


def fee(days_late):
    return max(0, days_late) * DAILY
