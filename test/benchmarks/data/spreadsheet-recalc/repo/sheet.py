"""The sheet: cells and their values."""

import re

from errors import BadName, SheetError
from evaluate import evaluate
from numfmt import display as number_display, literal_value
from parser import ParseError, parse

_CELL = re.compile(r"[A-Za-z]{1,2}\d+$")


class Sheet:
    def __init__(self):
        self.cells = {}

    def set(self, name, content):
        if not _CELL.match(name):
            raise BadName(name)
        self.cells[name.upper()] = content

    def value(self, name):
        if not _CELL.match(name):
            raise BadName(name)
        content = self.cells.get(name.upper(), "")
        if content == "":
            return None
        if content.startswith("="):
            try:
                tree = parse(content[1:])
            except ParseError:
                return SheetError("#PARSE!")
            try:
                return evaluate(tree, self)
            except RecursionError:
                return SheetError("#CYCLE!")
        if content.startswith("'"):
            return content[1:]
        n = literal_value(content.strip())
        if n is not None:
            return n
        if content.strip().upper() in ("TRUE", "FALSE"):
            return content.strip().upper() == "TRUE"
        return content

    def display(self, name):
        v = self.value(name)
        if v is None:
            return ""
        if isinstance(v, bool):
            return "TRUE" if v else "FALSE"
        if isinstance(v, float):
            return number_display(v)
        if isinstance(v, SheetError):
            return v.code
        return v
