"""Tokenizer."""

from .errors import SqlError

KEYWORDS = {"SELECT", "FROM", "WHERE", "ORDER", "BY", "ASC", "DESC", "LIMIT", "AS",
            "AND", "OR", "NOT", "NULL", "IS"}
OPS = ["<=", ">=", "==", "!=", "<>", "<", ">", "=", "+", "-", "*", "/", "(", ")", ",", "."]


def tokenize(sql):
    toks = []
    i = 0
    while i < len(sql):
        c = sql[i]
        if c.isspace():
            i += 1
        elif c.isdigit():
            j = i
            while j < len(sql) and (sql[j].isdigit() or sql[j] == "."):
                j += 1
            text = sql[i:j]
            toks.append(("num", float(text) if "." in text else int(text)))
            i = j
        elif c == "'":
            j = sql.index("'", i + 1)
            toks.append(("str", sql[i + 1:j]))
            i = j + 1
        elif c.isalpha() or c == "_":
            j = i
            while j < len(sql) and (sql[j].isalnum() or sql[j] == "_"):
                j += 1
            word = sql[i:j]
            toks.append(("kw", word.upper()) if word.upper() in KEYWORDS else ("name", word.lower()))
            i = j
        else:
            for op in OPS:
                if sql.startswith(op, i):
                    toks.append(("op", op))
                    i += len(op)
                    break
            else:
                raise SqlError("unrecognized token: %r" % c)
    toks.append(("eof", None))
    return toks
