"""Report values that occur more than once, in first-duplicate order."""


def duplicates(values):
    out = []
    for i, value in enumerate(values):
        for earlier in values[:i]:
            if earlier == value:
                if value not in out:
                    out.append(value)
                break
    return out
