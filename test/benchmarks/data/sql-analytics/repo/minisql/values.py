"""Value helpers."""


def to_number(v):
    if isinstance(v, str):
        try:
            return float(v) if "." in v else int(v)
        except ValueError:
            return 0
    return v


def compare(a, b):
    """-1, 0 or 1; NULL sorts first, numbers before text."""
    rank = lambda v: 0 if v is None else (1 if isinstance(v, (int, float)) else 2)
    if rank(a) != rank(b):
        return -1 if rank(a) < rank(b) else 1
    if a is None:
        return 0
    return (a > b) - (a < b)
