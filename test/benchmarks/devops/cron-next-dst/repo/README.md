# cron schedule

`next_fire(expr, after, tz)` answers "when does this job run next?" for the
scheduler. It must agree with the rules below exactly, in every time zone,
including the days the clocks change.

## Expressions

Five fields separated by whitespace: minute (0-59), hour (0-23), day of month
(1-31), month (1-12), day of week (0-7, where 0 and 7 are both Sunday).

Each field is a comma-separated list of elements:

- `*` every value
- `N` one value
- `A-B` an inclusive range, A <= B (`5-7` in day of week is Fri, Sat, Sun)
- `*/S`, `A-B/S` every S-th value of the field or range, starting at its first
- `A/S` the same as `A-MAX/S`
- months may be written `JAN`..`DEC`, days of week `SUN`..`SAT`, in any case,
  also inside ranges (`MON-FRI`)

Macros, in any case: `@yearly` and `@annually` = `0 0 1 1 *`, `@monthly` = `0 0 1 * *`,
`@weekly` = `0 0 * * 0`, `@daily` and `@midnight` = `0 0 * * *`, `@hourly` =
`0 * * * *`.

Anything else raises `CronError`: wrong field count, values out of range, a
step of 0, a reversed range, empty list elements, unknown names or macros.

A field is *unrestricted* when it is written starting with `*` (so `*/2` is
unrestricted, as in classic cron).

## Which days

A day matches when its month matches and:

- if day of month and day of week are both restricted, either one matches
  (`0 0 13 * FRI` runs on every 13th and every Friday);
- otherwise both must match.

## Which instants

Times are wall-clock times in the zone `tz` (an IANA name).

- A wall-clock time that happens once fires at that instant.
- A wall-clock time that happens twice (clocks going back) fires at its first
  occurrence. It fires at its second occurrence as well only when the hour
  field is unrestricted.
- Wall-clock times skipped when the clocks go forward fire once, at the
  instant the clocks jump (the first instant after the gap). However many
  skipped times match, that is one fire, and it is the same fire as a match
  on the first wall-clock time after the gap.

## API

- `parse(expr)` returns a `Cron` (raises `CronError`).
- `next_fire(expr, after, tz)`: `expr` is a string or a `Cron`; `after` is a
  timezone-aware datetime in any zone (naive raises `CronError`); `tz` is an
  IANA zone name (an unknown zone raises `CronError`). Returns the first fire instant strictly later than `after`,
  as an aware datetime in `ZoneInfo(tz)` with seconds and microseconds zero
  and `fold` set to 1 for the second occurrence of a repeated time. Returns
  `None` when the expression can never fire (`0 0 30 2 *`).
- `iter_fires(expr, after, tz, count)` returns the next `count` fires.

Each call must be fast: a job that runs once every few years is answered in
milliseconds, not by walking every minute.
