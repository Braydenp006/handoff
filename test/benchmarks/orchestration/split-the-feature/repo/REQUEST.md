# What the shop wants

"Let managers refund part of an order. They send `POST /refunds` with the order
and how many of each item came back, and get the amount, tax included. Clerks
may not do it. The day report should show what we gave back and what we kept.
Oh, and tax on totals is a cent short sometimes: half a cent should round up."

The tests for all of this are already in `tests/`, and most of them fail.
