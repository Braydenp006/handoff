# Accounts database

Accounts are rows in `users`. Deleting an account is a soft delete: the row
stays for the audit trail and gets a `deleted_at` timestamp. The email of a
soft-deleted account may be reused by a new registration, so the same email can
appear on several rows over time.

Emails are typed by the user. Nothing normalises them on the way in, so the
stored text keeps whatever case and surrounding spaces the user entered.

## Layout

- `schema.sql` — the schema for a fresh database, loaded by `app.init`.
- `migrations/` — the ordered migrations applied to databases that already
  exist, loaded by `app.migrate`. `0001_create_users.sql` is the original
  schema and is never edited; later files add the rules that came after it.
- `app.py` — the data access layer. It is deployed with the application; the
  database is the last line of defence, so the rules belong in SQL.

Production databases hold rows written long before any uniqueness rule existed,
including several rows per email, live and soft-deleted, differing in case and
surrounding spaces.
