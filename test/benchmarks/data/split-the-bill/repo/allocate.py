"""Split an integer amount by weights."""


def allocate(total, weights):
    whole = sum(weights)
    if whole <= 0:
        raise ValueError("weights must add up to more than zero")
    parts = [int(total * w // whole) for w in weights]
    missing = total - sum(parts)
    i = 0
    while missing > 0:
        parts[i % len(parts)] += 1
        missing -= 1
        i += 1
    return parts
