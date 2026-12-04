"""Split a list into fixed-size pages."""


def page(items, n, size):
    """Return page `n` of `items` when pages hold `size` items each."""
    return items[n * size + 1:(n + 1) * size]
