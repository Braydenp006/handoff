# regex

A small regular-expression engine for patterns users type into our search box.
`regex.search(pattern, text)` returns `(start, end)` of the first match, or
None; `regex.fullmatch(pattern, text)` returns whether the whole text matches;
`regex.compile(pattern)` only checks the pattern. A pattern outside the syntax
below raises `errors.PatternError` (from `compile`, `search` and `fullmatch`).

**Results must equal Python's** `re.search(pattern, text, re.ASCII).span()`
and `re.fullmatch(pattern, text, re.ASCII) is not None` for every pattern this
syntax accepts: the leftmost match, and among matches that start there the one
a backtracking engine finds first (greedy quantifiers try more first, lazy ones
fewer, alternatives left to right).

**Time:** a search is linear in `len(text)` for a fixed pattern, so a 20,000
character text answers well within a second, whatever the pattern (no
backtracking blow-up, no recursion limit).

## Syntax

- A literal character: anything except `. ^ $ * + ? { } [ ] ( ) | \`.
- Escapes: `\` before any of those, or before `-`, is that character; `\n` and
  `\t` are newline and tab; `\d \w \s` are ASCII digits, word characters
  (`[A-Za-z0-9_]`) and whitespace (space, `\t \n \r \f \v`), and `\D \W \S`
  their complements. Any other escape is a PatternError.
- `.` is any character except newline.
- A class `[...]` or `[^...]` holds characters, ranges `a-z` and the escapes
  above except `\D \W \S`. A `-` first or last in the class is literal. An
  empty class, a reversed range or an unclosed class is a PatternError.
- `^` matches only at the start of the text. `$` matches at the end of the
  text, and also just before a newline that is the text's last character.
- Groups `( )` and `(?: )`; any other `(?` is a PatternError, as is an
  unbalanced parenthesis.
- Alternation `|`; an empty alternative is allowed.
- Quantifiers `*`, `+`, `?`, `{m}`, `{m,}`, `{m,n}` (m and n are decimal, at
  most 1000, m <= n), each optionally followed by `?` to make it lazy. A
  quantifier with nothing before it, after `^` or `$`, or straight after another
  quantifier is a PatternError; so is a `{` that does not start a valid count.
- A quantifier that can repeat more than once (`*`, `+`, `{m,}`, or a maximum
  above 1) may not apply to something that can match the empty string, such as
  `(a*)*` or `(|a)+`: that is a PatternError.
