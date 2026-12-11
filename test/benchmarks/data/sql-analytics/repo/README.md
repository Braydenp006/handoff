# minisql

A small in-memory SQL engine in pure Python. Our report builder runs
analysts' saved queries through it on machines where we cannot ship SQLite,
and the answers have to be the ones SQLite gives. This file is the contract.

## API

```python
from minisql import Database, SqlError

db = Database()
db.create_table("t1", [("a", "INTEGER"), ("b", "TEXT"), ("c", "")])
db.insert("t1", [(1, "x", None), (2.5, "7", "y")])
rows = db.query("SELECT a, b FROM t1 WHERE a > 1")   # -> [(2.5, '7')]
```

- `create_table(name, columns)`: `columns` is a list of `(name, declared_type)`.
  The declared type is one of `INTEGER`, `REAL`, `TEXT`, `NUMERIC` or `""`.
- `insert(name, rows)`: each row is a tuple of `None`, `int`, `float` or `str`,
  one per column, stored as SQLite stores a bound value in a column of that
  declared type (its column affinity).
- `query(sql)`: one `SELECT` statement; returns a `list` of `tuple`s of
  `None`, `int`, `float` or `str`.
- Any statement SQLite 3.45 rejects, when it is prepared or when it runs,
  raises `SqlError` (the message is free). Nothing else may escape `query`.

## The rule

For every statement in the subset below, `query` returns exactly what
`sqlite3.connect(":memory:").execute(sql).fetchall()` returns in SQLite 3.45
after the same `CREATE TABLE` and `INSERT`s: the same rows, and in each cell
the same Python type and value (`3` is not `3.0`, `-0.0` is not `0.0`).
When the statement has a top-level `ORDER BY`, rows must come in that order
(rows whose sort keys tie may come in any order); otherwise any order is
fine. Where SQLite's own answer depends on how it happens to scan a table,
the check does not ask that question.

## The subset

- `[WITH [RECURSIVE] cte, ...] SELECT [DISTINCT] result, ... FROM from
  [WHERE e] [GROUP BY e, ...] [HAVING e] [WINDOW name AS (spec), ...]`,
  where a result is `*` or `e [AS name]`. A `cte` is
  `name [(col, ...)] AS (select)`; a recursive one is a compound of an
  initial select and recursive selects (`UNION` or `UNION ALL`, which may
  have their own `ORDER BY` and `LIMIT`), and later CTEs may use earlier ones.
- Compound selects with `UNION`, `UNION ALL`, `INTERSECT` and `EXCEPT`,
  followed by an optional `ORDER BY` and `LIMIT`.
- `ORDER BY` terms are expressions, result-column positions or result
  aliases, each with an optional `COLLATE`, `ASC` or `DESC` and
  `NULLS FIRST` or `NULLS LAST`. `LIMIT n [OFFSET m]` and `LIMIT m, n`.
- `from` is tables, CTEs and `(select)` subqueries, each with an optional
  alias (`t1 x`, `t1 AS x`), joined by `,`, `CROSS JOIN`, `JOIN`,
  `INNER JOIN`, `LEFT [OUTER] JOIN` with `ON`.
- Expressions: integer, real, string and `NULL` literals; `col` and
  `alias.col`; unary `-`, `+`, `NOT`; `||`, `*`, `/`, `%`, `+`, `-`, `<`, `<=`,
  `>`, `>=`, `=`, `==`, `!=`, `<>`, `IS [NOT]`, `[NOT] IN (list)`,
  `[NOT] IN (select)`, `[NOT] LIKE ... [ESCAPE ...]`, `[NOT] GLOB`,
  `[NOT] BETWEEN ... AND ...`, `AND`, `OR`; `e COLLATE BINARY|NOCASE|RTRIM`;
  `CASE` in both forms; `CAST(e AS type)`; `[NOT] EXISTS (select)`;
  `(select)` as a value. Subqueries may refer to columns of the query around
  them.
- Scalar functions: `abs`, `length`, `upper`, `lower`, `typeof`, `coalesce`,
  `ifnull`, `nullif`, `substr` and `substring` (2 or 3 arguments), `round`
  (1 or 2), `instr`, `replace`, `trim`, `ltrim`, `rtrim`, `min`/`max` with 2+
  arguments, `printf` and `format` (every conversion and flag SQLite has),
  `quote`, `hex`, `char`, `unicode`, `concat`, `concat_ws`, `sign`, `iif`,
  `like` and `glob` (2 or 3 arguments).
- Aggregates: `count(*)`, `count`, `sum`, `total`, `avg`, `min`, `max`, each
  but `count(*)` also with `DISTINCT`; `group_concat(e [, sep])` and
  `string_agg(e, sep)`, each with an optional `ORDER BY` inside the call;
  every aggregate with an optional `FILTER (WHERE e)`.
- Window functions: `row_number`, `rank`, `dense_rank`, `percent_rank`,
  `cume_dist`, `ntile`, `lag` and `lead` (1 to 3 arguments), `first_value`,
  `last_value`, `nth_value`, and every aggregate above used with
  `OVER (spec)` or `OVER name`. A spec is `[name] [PARTITION BY e, ...]
  [ORDER BY ...] [frame]`, the frame `ROWS`, `RANGE` or `GROUPS` with
  `UNBOUNDED PRECEDING`, `n PRECEDING`, `CURRENT ROW`, `n FOLLOWING` and
  `UNBOUNDED FOLLOWING` bounds and an optional `EXCLUDE NO OTHERS`,
  `EXCLUDE CURRENT ROW`, `EXCLUDE GROUP` or `EXCLUDE TIES`.

That means everything that goes with it in SQLite: type affinity of columns
and expressions, which comparisons convert their operands, how text becomes a
number, integer overflow, real arithmetic and rounding, how `NULL` flows
through every operator, function and aggregate, how equal keys of different
types group and sort, which value a compound keeps, which names are ambiguous
and which statements are errors; which collation a comparison, `GROUP BY`,
`DISTINCT` or `ORDER BY` uses; which affinity a column of a CTE or a
subquery in `FROM` has; and every frame of every window, including what
`group_concat` gives as rows enter and leave a frame.

## Speed

Tables of 50,000 rows are normal. Equality joins, `IN (select)`,
uncorrelated subqueries, `GROUP BY`, `DISTINCT`, `ORDER BY`, compounds,
window functions over sliding frames, recursive CTEs of 20,000 rows,
ordered `group_concat` and `printf` must each finish in a few seconds on
such tables, with Python's default recursion limit.

## Rules for the code

- Pure Python 3 standard library. The engine must not import `sqlite3` (it is
  not there where we run); use it as much as you like in your own tests.
- Keep `minisql/__init__.py` and `minisql/errors.py` as they are.
