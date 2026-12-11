# Task: make the spreadsheet engine follow its contract

Category: data

Scope: sheet.py, parser.py, evaluate.py, numfmt.py

Read only: README.md, sheet.py, parser.py, evaluate.py, numfmt.py, errors.py, tests/test_sheet.py

Where to look: the tokenizer and grammar in parser.py, the operators and functions in evaluate.py, number literals and display in numfmt.py, storage and recalculation in sheet.py.

Do not touch: errors.py, tests/, README.md.

Our team spreadsheet's engine was a weekend prototype. It computes in floats,
gets precedence wrong, has half the functions, recomputes everything on every
read and overflows the stack on long chains. README.md is the full contract,
and every rule in it is checked against a reference engine on random sheets.
- Values are exact `Fraction`s; display follows README's rounding rules.
- Every operator, conversion, comparison, function and error code exactly as
  README says, including which error wins when there are several.
- Cycles are found from what a formula names, `IF` branches included.
- 30,000-cell chains and cycles work with Python's default recursion limit, and
  reads reuse earlier work until something they depend on changes.
- Keep `Sheet`, `set`, `value`, `display` and `errors.py` as they are.
Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
