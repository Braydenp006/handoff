# Task: make next_fire exact across daylight saving changes

Category: devops

Scope: cronexpr.py, schedule.py

Read only: README.md, cronexpr.py, schedule.py, errors.py, tests/test_schedule.py

Where to look: the parser in cronexpr.py, the minute-by-minute search in schedule.py.

Do not touch: errors.py, tests/, README.md.

The scheduler asks `next_fire` when each job runs next. Jobs fired twice or
not at all on the nights the clocks change, and some never ran at all.
README.md is the contract: the syntax, the day rule, and the wall-clock rules.
- Parse the full syntax: names, macros, `A/S`, day of week 7, and reject
  everything else with `CronError`.
- Day of month and day of week combine the way README.md says.
- Skipped, repeated and ordinary wall-clock times fire exactly as README.md
  says, in any IANA zone (30- and 45-minute offsets and shifts included),
  with the right `fold` on the result.
- `None` only for expressions that can never fire; rare jobs (Feb 29) are
  found in milliseconds.
- Keep `parse`, `next_fire`, `iter_fires` and `CronError` as they are.
Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
