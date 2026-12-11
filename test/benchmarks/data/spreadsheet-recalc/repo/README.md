# sheet

The calculation engine behind our team spreadsheet. This file is the contract:
every rule below is tested, and nothing outside it is.

## API (sheet.py)

- `Sheet()` makes an empty sheet. `sheet.set(name, content)` stores a cell's
  content (a `str`; `""` empties the cell). `sheet.value(name)` gives the cell's
  value and `sheet.display(name)` its text. Calls may come in any order, any
  number of times: a value always reflects every `set` made before it.
- A cell name is a column of one or two letters (A..Z, AA..ZZ) and a row
  1..9999 written without leading zeros, case-insensitive (`b7` is `B7`). Any
  other name passed to `set`, `value` or `display` raises `errors.BadName`.
- Values: empty is `None`, a number is a `fractions.Fraction` (exact, never a
  float, even when whole), text is `str`, a boolean is `bool`, an error is
  `errors.SheetError(code)` (compare by `==`).

## Content

`set` classifies content: `""` is empty. A leading `=` makes a formula (the
rest). A leading `'` makes text of the rest. Otherwise, the content with
surrounding spaces and tabs removed is a number if it is a *number literal*,
`TRUE` or `FALSE` (any case) is a boolean, and anything else is text, kept
exactly as typed.

A *number literal* is an optional `+` or `-`, then digits with an optional
fraction (`12`, `12.`, `12.5`, `.5`), then an optional exponent: `e` or `E`, an
optional sign and 1 to 3 digits. Digits are ASCII `0`-`9` only. Its value is
exact: `0.1` is 1/10.

## Display

A number shows exactly in decimal when it has at most 10 digits after the point;
otherwise it is rounded to 10 places, ties to even. Trailing zeros after the
point and a trailing point are dropped, a zero shows as `0` (never `-0`), and
there is never an exponent: 1/3 is `0.3333333333`, 2.50 is `2.5`, 10^20 is
`100000000000000000000`, -1/10^12 is `0`. Text shows as itself, booleans as
`TRUE`/`FALSE`, errors as their code, empty as `""`.

## Formulas

Tokens, with spaces and tabs between them ignored: number literals (no sign:
signs are operators), strings `"..."` where `""` is a quote inside, names
`[A-Za-z_][A-Za-z0-9_]*`, the operators `+ - * / ^ & = <> < <= > >=`, and
`( ) , :`. Any other character is a parse error. A name followed by `(`
(spaces allowed between) is a function call; otherwise a name of
letters then digits (`A1`, `zz10`, `ABC1`, `A0`) is a cell reference, `TRUE` and
`FALSE` (any case) are booleans, and any other name is an unknown name. A range
is a reference, `:`, a reference (corners in any order).

Precedence, loosest first: comparisons `= <> < <= > >=`; `&`; `+ -`; `* /`;
prefix `-` and `+` (repeatable); `^`, which binds tighter than a prefix sign on
its left and takes a signed operand on its right, and groups to the right:
`-2^2` is -4, `2^-1` is 1/2, `2^3^2` is 512. Every binary operator except `^`
groups to the left. A formula that does not fit this grammar, that is empty, or
that calls a known function with the wrong number of arguments (see below) has
the value `#PARSE!`; so does `F(1,)` or `F(,1)`.

## Evaluation

- A reference gives the cell's value (empty included). A reference whose column
  is past ZZ, or whose row is 0, over 9999 or has a leading zero, gives `#REF!`;
  so does a range with such a corner or with more than 10,000 cells. An unknown
  name gives `#NAME?`.
- A range is only allowed as a whole argument of a function. Anywhere else (in
  parentheses, as an operand, as a formula on its own) it gives `#VALUE!`, and so
  does a range passed where a function wants a single value.
- A binary operator works out both operands, left first. If the left one is an
  error that is the result, else if the right one is an error that is the
  result. Only then are the operands converted, left first.
- Arithmetic (`+ - * / ^`, prefix signs) converts to a number: a number as is,
  empty as 0, TRUE as 1, FALSE as 0, text that is a number literal once spaces
  and tabs around it are removed as that number, other text `#VALUE!`. `/` by
  zero is `#DIV/0!`. For `^` the exponent must be a whole number (else `#NUM!`)
  of at most 1000 in size (else `#NUM!`); 0 to a negative power is `#DIV/0!`,
  0^0 is 1.
- `&` converts to text: a number as it displays, booleans as `TRUE`/`FALSE`,
  empty as `""`.
- Comparisons give a boolean. An empty side takes the other side's kind (0, `""`
  or FALSE; two empties are equal). Different kinds order number < text <
  boolean. Numbers compare by value, booleans FALSE < TRUE, and text by code
  point after turning only the letters A-Z into a-z.
- A formula whose result is empty has the value 0. A cell that depends on itself
  (see Cycles) has `#CYCLE!`.

## Functions

Names are case-insensitive. A function not listed is `#NAME?` (its arguments are
not worked out and not counted, but must still parse). Apart from `IF`,
`IFERROR` and `COUNT`, a function works like an operator: first all argument
values, left to right, with a range argument read row by row, left to right, top
row first; the first error among them (a bad range and a range in a single-value
place being errors too) is the result; only then the conversions, left to right,
where the first that fails is the result.

- `SUM`, `AVERAGE`, `MIN`, `MAX` (1 or more arguments): a single-value argument
  converts as for arithmetic and always counts; in a range only number cells
  count, and text, booleans and empty cells are skipped. `AVERAGE` divides the
  sum by how many numbers counted. With no numbers, `SUM`, `MIN` and `MAX` give
  0 and `AVERAGE` gives `#DIV/0!`.
- `COUNT` (1 or more): how many values are numbers, over single values and range
  cells alike (no conversion: the text `"3"` is not a number). It never gives an
  error; an error value simply is not a number.
- `AND`, `OR` (1 or more): a single-value argument converts to a boolean as for
  `IF` and always counts; in a range booleans count, numbers count as not-zero,
  and text and empty cells are skipped. With nothing counted: `#VALUE!`.
- `NOT(x)`: x converts as for `IF`, then negated.
- `IF(test, then)` or `IF(test, then, else)`: test converts to a boolean
  (booleans as is, a number is TRUE when not 0, empty is FALSE, text `TRUE` or
  `FALSE` in any case with spaces and tabs around it removed, other text
  `#VALUE!`); an error test is the result. Only the chosen branch is worked out,
  and its value is the result as it is (empty included); a missing else is FALSE.
- `IFERROR(x, fallback)`: x, unless x is an error; then fallback.
- `CONCAT` (1 or more): every value, range cells included, converted as for `&`
  and joined.
- `LEN(x)`: the number of characters of x converted as for `&`.
- `ABS(x)`: x converted as for arithmetic, without its sign.
- `ROUND(x, places)`: both convert as for arithmetic; places drops any fraction
  (toward zero) and must then be from -10 to 10 (else `#NUM!`); x is rounded to
  that many places (to tens, hundreds... when negative), ties away from zero.

## Cycles

A formula depends on every cell it names, through references and through every
cell of its ranges, whether or not that part is worked out (an `IF` branch that
is not taken still counts). Bad references and ranges, and formulas with the
value `#PARSE!`, name nothing. A cell that can reach itself through these
dependencies has the value `#CYCLE!`; a cell that only reads such a cell gets
its value like any other value.

## Size and speed

A sheet may hold chains and cycles of 30,000 cells: reading any cell must work
whatever the chain's length (no recursion limit), and a read must not redo work
an earlier read already did when nothing it depends on has changed since.
