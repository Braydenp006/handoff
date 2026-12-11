"""search and fullmatch for the syntax in README.md."""

import matcher
from errors import PatternError  # noqa: F401  (part of the API)
from parser import parse


def compile(pattern):
    """Check the pattern, raising PatternError, and return its parsed form."""
    return parse(pattern)


def search(pattern, text):
    """(start, end) of the first match, as re.search(...).span(), or None."""
    return matcher.search(compile(pattern), text)


def fullmatch(pattern, text):
    """True when the whole text matches, as re.fullmatch."""
    return matcher.fullmatch(compile(pattern), text)
