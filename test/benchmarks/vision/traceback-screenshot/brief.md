# Task: fix the shipping quote from the failing CI screenshot

Category: vision

Scope: shipping.py

Read only: screenshot.png, shipping.py

Do not touch: screenshot.png.

`screenshot.png` is a terminal capture from CI. It shows the test source that ran and the
assertion that failed. The expected values are in the image, not in the repository:
`shipping.py` has no tests and the screenshot is the only record of what the quote should be.

Read the screenshot and fix `quote(grams)` so it matches every expectation shown. Keep the flat
rate for parcels up to and including 1000 grams, and bill heavier parcels at the per-kilogram
rate shown by the expected values. Round the result to two decimal places so prices compare
cleanly. Do not edit the screenshot or add tests.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
