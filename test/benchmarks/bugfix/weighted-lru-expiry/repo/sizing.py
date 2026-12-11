"""How much a cached value weighs."""


def weigh(value):
    if isinstance(value, (str, bytes)):
        return len(value)
    if isinstance(value, (list, tuple)):
        return max(1, len(value))
    return 1
