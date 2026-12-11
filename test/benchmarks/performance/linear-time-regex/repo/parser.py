"""Pattern text to a syntax tree. The supported syntax is in README.md.

Nodes are tuples:
  ("lit", ch)                one character
  ("any",)                   .
  ("class", chars, negated)  [...]
  ("cat", [nodes])           one after another
  ("alt", [nodes])           first alternative that works, in order
  ("star", node) / ("plus", node) / ("opt", node)
  ("bol",) / ("eol",)        ^ and $
"""

from errors import PatternError

SHORTHAND = {
    "d": lambda c: c.isdigit(),
    "w": lambda c: c.isalnum(),
    "s": lambda c: c.isspace(),
}


class _Parser:
    def __init__(self, text):
        self.text = text
        self.pos = 0

    def peek(self):
        return self.text[self.pos] if self.pos < len(self.text) else None

    def parse(self):
        node = self.alternation()
        if self.peek() is not None:
            raise PatternError("unbalanced )")
        return node

    def alternation(self):
        branches = [self.sequence()]
        while self.peek() == "|":
            self.pos += 1
            branches.append(self.sequence())
        return branches[0] if len(branches) == 1 else ("alt", branches)

    def sequence(self):
        items = []
        while self.peek() is not None and self.peek() not in "|)":
            atom = self.atom()
            ch = self.peek()
            if ch == "*":
                atom, self.pos = ("star", atom), self.pos + 1
            elif ch == "+":
                atom, self.pos = ("plus", atom), self.pos + 1
            elif ch == "?":
                atom, self.pos = ("opt", atom), self.pos + 1
            items.append(atom)
        return ("cat", items)

    def atom(self):
        ch = self.text[self.pos]
        self.pos += 1
        if ch == "(":
            inner = self.alternation()
            if self.peek() != ")":
                raise PatternError("missing )")
            self.pos += 1
            return inner
        if ch == "[":
            end = self.text.index("]", self.pos)
            body = self.text[self.pos:end]
            self.pos = end + 1
            if body.startswith("^"):
                return ("class", set(body[1:]), True)
            return ("class", set(body), False)
        if ch == ".":
            return ("any",)
        if ch == "^":
            return ("bol",)
        if ch == "$":
            return ("eol",)
        if ch == "\\":
            esc = self.text[self.pos]
            self.pos += 1
            if esc in SHORTHAND:
                return ("class", SHORTHAND[esc], False)
            if esc.lower() in SHORTHAND:
                return ("class", SHORTHAND[esc.lower()], True)
            return ("lit", esc)
        if ch in "*+?":
            raise PatternError("nothing to repeat")
        return ("lit", ch)


def parse(text):
    return _Parser(text).parse()
