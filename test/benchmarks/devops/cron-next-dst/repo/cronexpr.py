"""Parse five-field cron expressions."""
from collections import namedtuple

from errors import CronError

Cron = namedtuple("Cron", "minutes hours days months weekdays text")

# name, low, high
FIELDS = [
    ("minute", 0, 59),
    ("hour", 0, 23),
    ("day of month", 1, 31),
    ("month", 1, 12),
    ("day of week", 0, 6),
]


def _field(text, field):
    name, low, high = field
    values = set()
    for element in text.split(","):
        step = 1
        if "/" in element:
            element, step_text = element.split("/", 1)
            step = int(step_text)
        if element == "*":
            start, end = low, high
        elif "-" in element:
            first, last = element.split("-", 1)
            start, end = int(first), int(last)
        else:
            start = end = int(element)
        if start < low or end > high:
            raise CronError("%s out of range" % name)
        values.update(range(start, end + 1, step))
    return values


def parse(expr):
    parts = expr.split()
    if len(parts) != 5:
        raise CronError("expected 5 fields, got %d" % len(parts))
    try:
        sets = [_field(part, field) for part, field in zip(parts, FIELDS)]
    except ValueError as error:
        if isinstance(error, CronError):
            raise
        raise CronError(str(error))
    return Cron(*[frozenset(s) for s in sets], text=expr)
