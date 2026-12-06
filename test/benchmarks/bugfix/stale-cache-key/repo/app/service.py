"""The service callers use."""

from app.cache import MemoCache
from app.catalog import CATALOGS
from app.keys import build_key
from app.render import render


class Greeter:
    def __init__(self, cache=None):
        self.cache = MemoCache() if cache is None else cache

    def greet(self, name, locale="en"):
        if locale not in CATALOGS:
            raise ValueError("unknown locale: %s" % (locale,))
        key = build_key("greeting", name=name)
        return self.cache.get_or_compute(key, lambda: render(locale, name))
