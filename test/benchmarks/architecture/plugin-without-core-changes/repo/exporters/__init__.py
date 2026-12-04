"""Exporter registry."""

_REGISTRY = {}


def register(name):
    def decorate(function):
        _REGISTRY[name] = function
        return function

    return decorate


def names():
    return sorted(_REGISTRY)


def export(name, rows):
    try:
        function = _REGISTRY[name]
    except KeyError:
        raise ValueError("unknown exporter: %s" % name) from None
    return function(rows)


from .loader import load_all  # noqa: E402  (re-exported for callers and tests)
