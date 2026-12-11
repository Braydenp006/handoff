"""Errors the engine reports. Do not change: the tests compare against these."""


class BadName(ValueError):
    """A cell name outside A1..ZZ9999 was passed to set, value or display."""


class SheetError:
    """An error value held by a cell, such as #DIV/0!. Compare with ==."""

    __slots__ = ("code",)

    def __init__(self, code):
        self.code = code

    def __eq__(self, other):
        return isinstance(other, SheetError) and other.code == self.code

    def __ne__(self, other):
        return not self == other

    def __hash__(self):
        return hash(("SheetError", self.code))

    def __repr__(self):
        return "SheetError(%r)" % self.code
