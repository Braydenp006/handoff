"""When does a cron job fire next."""
from datetime import timedelta
from zoneinfo import ZoneInfo

from cronexpr import Cron, parse

LIMIT = timedelta(days=366)


def _cron(expr):
    return expr if isinstance(expr, Cron) else parse(expr)


def _matches(cron, moment):
    return (
        moment.minute in cron.minutes
        and moment.hour in cron.hours
        and moment.day in cron.days
        and moment.month in cron.months
        and (moment.weekday() + 1) % 7 in cron.weekdays
    )


def next_fire(expr, after, tz):
    cron = _cron(expr)
    zone = ZoneInfo(tz)
    moment = after.astimezone(zone).replace(second=0, microsecond=0) + timedelta(minutes=1)
    end = moment + LIMIT
    while moment < end:
        if _matches(cron, moment):
            return moment
        moment += timedelta(minutes=1)
    return None


def iter_fires(expr, after, tz, count):
    cron = _cron(expr)
    fires = []
    for _ in range(count):
        after = next_fire(cron, after, tz)
        if after is None:
            break
        fires.append(after)
    return fires
