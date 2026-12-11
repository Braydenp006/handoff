"""The sheet: cells, their contents, and values kept up to date."""

import re
from fractions import Fraction

from errors import BadName, SheetError
from evaluate import Evaluator
from numfmt import display as number_display, literal_value, strip_blanks
from parser import ParseError, dependencies, parse, range_cells

_CELL = re.compile(r"([A-Za-z]{1,2})([1-9][0-9]{0,3})\Z")
_PARSE = SheetError("#PARSE!")
_CYCLE = SheetError("#CYCLE!")


def cell_key(name):
    m = _CELL.match(name) if isinstance(name, str) else None
    if not m:
        raise BadName(name)
    col = 0
    for ch in m.group(1).upper():
        col = col * 26 + ord(ch) - 64
    return (col, int(m.group(2)))


class _Cell:
    __slots__ = ("kind", "data", "deps")

    def __init__(self, kind, data, deps):
        self.kind = kind  # "const" or "formula"
        self.data = data  # the value, or the parsed tree (None: #PARSE!)
        self.deps = deps


class Sheet:
    def __init__(self):
        self._cells = {}
        self._cache = {}
        self._users = {}  # cell -> cells whose formulas name it

    def _classify(self, content):
        if content == "":
            return None
        if content[0] == "=":
            try:
                tree = parse(content[1:])
            except ParseError:
                return _Cell("formula", None, frozenset())
            return _Cell("formula", tree, frozenset(dependencies(tree, set())))
        if content[0] == "'":
            return _Cell("const", content[1:], frozenset())
        stripped = strip_blanks(content)
        q = literal_value(stripped)
        if q is not None:
            return _Cell("const", q, frozenset())
        if stripped.upper() in ("TRUE", "FALSE"):
            return _Cell("const", stripped.upper() == "TRUE", frozenset())
        return _Cell("const", content, frozenset())

    def set(self, name, content):
        key = cell_key(name)
        if not isinstance(content, str):
            raise TypeError("content must be a str")
        old = self._cells.get(key)
        if old is not None:
            for d in old.deps:
                users = self._users.get(d)
                if users is not None:
                    users.discard(key)
        cell = self._classify(content)
        if cell is None:
            self._cells.pop(key, None)
        else:
            self._cells[key] = cell
            for d in cell.deps:
                self._users.setdefault(d, set()).add(key)
        self._invalidate(key)

    def _invalidate(self, key):
        stack = [key]
        cache = self._cache
        seen = {key}
        while stack:
            k = stack.pop()
            cache.pop(k, None)
            for u in self._users.get(k, ()):
                if u not in seen and u in cache:
                    seen.add(u)
                    stack.append(u)

    def value(self, name):
        return self._value(cell_key(name))

    def display(self, name):
        v = self.value(name)
        if v is None:
            return ""
        if isinstance(v, bool):
            return "TRUE" if v else "FALSE"
        if isinstance(v, Fraction):
            return number_display(v)
        if isinstance(v, SheetError):
            return v.code
        return v

    def _value(self, key):
        if key in self._cache:
            return self._cache[key]
        cell = self._cells.get(key)
        if cell is None:
            return None
        if cell.kind == "const":
            return cell.data
        self._resolve(key)
        return self._cache[key]

    def _pending(self, key):
        cell = self._cells.get(key)
        return cell is not None and cell.kind == "formula" and key not in self._cache

    def _resolve(self, root):
        """Tarjan's SCCs over formula cells not yet worked out, without recursion."""
        index = {}
        low = {}
        on_stack = set()
        stack = []
        counter = 0
        work = [(root, iter(self._cells[root].deps))]
        index[root] = low[root] = counter
        counter += 1
        stack.append(root)
        on_stack.add(root)
        while work:
            node, it = work[-1]
            advanced = False
            for dep in it:
                if not self._pending(dep):
                    continue
                if dep not in index:
                    index[dep] = low[dep] = counter
                    counter += 1
                    stack.append(dep)
                    on_stack.add(dep)
                    work.append((dep, iter(self._cells[dep].deps)))
                    advanced = True
                    break
                if dep in on_stack:
                    low[node] = min(low[node], index[dep])
            if advanced:
                continue
            work.pop()
            if work:
                parent = work[-1][0]
                low[parent] = min(low[parent], low[node])
            if low[node] == index[node]:
                component = []
                while True:
                    w = stack.pop()
                    on_stack.discard(w)
                    component.append(w)
                    if w == node:
                        break
                if len(component) > 1 or node in self._cells[node].deps:
                    for w in component:
                        self._cache[w] = _CYCLE
                else:
                    self._cache[node] = self._compute(node)

    def _compute(self, key):
        tree = self._cells[key].data
        if tree is None:
            return _PARSE
        v = Evaluator(self._value).single(tree)
        return Fraction(0) if v is None else v
