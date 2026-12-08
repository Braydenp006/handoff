# Task: Kill the mutants: test the usage meter

Category: tests

Scope: repo/test_module.py, repo/tests/test_billing.py

Read only: repo/, README.md

Where to look: the sampling rules and cycle report in `metering.usage`, the tier table and block rounding in `metering.billing`.

Do not touch: the library itself; only add the tests.

Write `repo/test_module.py` for `metering.usage` and `repo/tests/test_billing.py` for `metering.billing`. The library must keep behaving like this, and the tests must say so:

1. A reading that goes up counts as usage: the increase between two consecutive readings is billable.
2. A reading that is `None` or negative is not a reading: it is skipped, adding no usage and losing nothing; a later reading still counts everything since the last real one.
3. A reading below the previous one means the counter restarted: the restart adds no usage, and later readings are measured from the new, lower number.
4. Billable units are the sum of the increases minus the free allowance, never negative: usage below the allowance is 0, not a credit.
5. A cycle report states the billable units, the tier reached, the overage (units beyond what the tier includes), the units rounded up to whole blocks, and the individual increases.
6. A quantity exactly on a tier floor is already in that tier, not the one below; overage is 0 inside what the tier includes, and units that already form whole blocks are not rounded up again.
7. Block rounding rejects a quantum of zero or less with `ValueError`.

The benchmark's hidden check runs your tests against the library and against deliberately broken copies of it, and passes only when the tests pass on the real thing and fail on the broken ones: a happy-path suite, or a single file, will not get there.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
