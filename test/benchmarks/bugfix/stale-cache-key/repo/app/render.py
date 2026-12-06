"""The expensive step: composing one greeting from the catalogue."""

from app.catalog import CATALOGS

# How many greetings were actually composed. Tests and the acceptance check read
# this to see whether the cache did its job.
calls = 0


def reset():
    global calls
    calls = 0


def render(locale, name):
    global calls
    calls += 1
    template = CATALOGS[locale]["greeting"]
    return template.format(name=name)
