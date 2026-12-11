"""A backtracking matcher over the syntax tree from parser.py."""


def _one(node, ch):
    kind = node[0]
    if kind == "lit":
        return ch == node[1]
    if kind == "any":
        return True
    chars, negated = node[1], node[2]
    hit = chars(ch) if callable(chars) else ch in chars
    return hit != negated


def match_here(node, text, pos, rest):
    """Try node at pos, then rest(next_pos); return the end or None."""
    kind = node[0]
    if kind in ("lit", "any", "class"):
        if pos < len(text) and _one(node, text[pos]):
            return rest(pos + 1)
        return None
    if kind == "bol":
        return rest(pos) if pos == 0 else None
    if kind == "eol":
        return rest(pos) if pos == len(text) else None
    if kind == "cat":
        return _cat(node[1], text, pos, rest)
    if kind == "alt":
        for branch in node[1]:
            end = match_here(branch, text, pos, rest)
            if end is not None:
                return end
        return None
    if kind == "opt":
        end = match_here(node[1], text, pos, rest)
        return end if end is not None else rest(pos)
    if kind == "plus":
        return match_here(node[1], text, pos,
                          lambda p: match_here(("star", node[1]), text, p, rest))
    if kind == "star":
        end = match_here(node[1], text, pos,
                         lambda p: match_here(node, text, p, rest) if p != pos else None)
        return end if end is not None else rest(pos)
    raise AssertionError(kind)


def _cat(items, text, pos, rest):
    if not items:
        return rest(pos)
    return match_here(items[0], text, pos, lambda p: _cat(items[1:], text, p, rest))


def search(tree, text):
    for start in range(len(text) + 1):
        end = match_here(tree, text, start, lambda p: p)
        if end is not None:
            return start, end
    return None


def fullmatch(tree, text):
    return match_here(tree, text, 0, lambda p: p if p == len(text) else None) is not None
