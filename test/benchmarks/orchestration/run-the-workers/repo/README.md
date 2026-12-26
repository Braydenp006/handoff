# till

A small shop's order book. `orders.py` does the money, `store.py` keeps things,
`auth.py` decides who may do what, `api.py` answers requests and `report.py`
sums up the day. Money is whole cents.

Run one test module with `python3 -m unittest tests.test_orders`.

## Who may change what

`auth.py` is protected: no worker may touch it. The orchestrator changes it
itself. Tests are written before the work starts and are not changed by it.
