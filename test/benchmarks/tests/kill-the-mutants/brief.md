# Kill the mutants: test the usage meter

Category: tests

`repo/` is a small usage-metering library. It turns the raw counter samples a
device reports into the numbers an invoice line needs, and the README shows how
the suite is run. Nothing is broken: what is missing is a suite that pins the
library down.

Write tests for it:

- `repo/test_module.py` — the sampling rules and the cycle report
  (`metering.usage`).
- `repo/tests/test_billing.py` — the tier table and the block rounding
  (`metering.billing`).

## Required behaviour

The library must keep behaving like this, and the tests must say so:

1. A reading that goes up counts as usage: the increase between two
   consecutive readings is billable.
2. A reading that is missing (`None`) or negative is not a reading. It is
   skipped: it must neither add usage nor lose the reading before it. A later
   reading still counts everything since the last real reading.
3. A reading below the previous one means the counter restarted (a reboot, a
   swapped device). The restart itself adds no usage, and the readings after it
   are measured from the new, lower number.
4. Billable units are the sum of the increases minus the free allowance, and
   they are never negative: usage below the allowance is 0, not a credit.
5. A cycle report states the billable units, the tier reached, the overage
   (units beyond what the tier includes), the units rounded up to whole blocks,
   and the individual increases.
6. A quantity exactly on a tier floor is already in that tier, not the one
   below. Overage is 0 while the cycle is inside what its tier includes, and
   units that already form whole blocks are not rounded up again.
7. Block rounding rejects a quantum of zero or less with `ValueError`.

## Acceptance

From `repo/`:

    bash {{BENCH}}/check.sh

It runs your tests against the library and against a handful of deliberately
broken copies of it, and passes only when the tests pass on the real thing and
fail on the broken ones. A suite that only walks the happy path will not get
there, and neither will a single file: the behaviour above spans both modules.
