# Inventory database

`repo.py` is the only data access layer. It enables foreign keys per
connection, loads `schema.sql`, and exposes small helpers for warehouses,
products, stock and reservations.

`schema.sql` is deployed with the application. Validation currently lives in
Python, so scripts that connect directly can write impossible rows. The schema
should reject them instead; `repo.py` stays as it is.
