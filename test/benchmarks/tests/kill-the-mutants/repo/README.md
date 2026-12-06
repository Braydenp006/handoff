# metering

Turns the raw counter samples a device reports into the numbers an invoice
line needs.

    import metering
    metering.billable_units([0, 1200, None, 900], free=100)
    metering.cycle_report([0, 6000], free=0, quantum=100)

- `metering/usage.py` — samples in, billable units and a cycle report out.
- `metering/billing.py` — the tier table and the block rounding.

Run the tests with:

    python3 -m unittest discover -s . -p 'test_*.py' -t .
