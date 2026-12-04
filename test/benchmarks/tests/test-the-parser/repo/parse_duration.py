"""Parse short human durations such as '1h30m' or '45s' into seconds."""

_UNITS = {"h": 3600, "m": 60, "s": 1}


def parse_duration(s):
    """Return the number of seconds in `s`, raising ValueError if malformed."""
    if not s:
        raise ValueError("empty duration")
    total = 0
    digits = ""
    for ch in s:
        if ch.isdigit():
            digits += ch
        elif ch in _UNITS:
            if not digits:
                raise ValueError("missing number before %r" % ch)
            total += int(digits) * _UNITS[ch]
            digits = ""
        else:
            raise ValueError("bad character %r" % ch)
    if digits:
        raise ValueError("missing unit after %r" % digits)
    return total
