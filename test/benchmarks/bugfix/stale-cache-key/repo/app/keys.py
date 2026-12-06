"""Cache keys for composed greetings.

Only the parameters named in KEYED_PARAMS take part in a key. Everything else
passed to `build_key` is assumed not to change the composed string, so two
calls that differ only in those parameters share one entry.
"""

KEYED_PARAMS = ("name",)


def build_key(operation, **params):
    parts = [operation]
    for field in KEYED_PARAMS:
        if field in params:
            parts.append("%s=%s" % (field, params[field]))
    return "|".join(parts)
