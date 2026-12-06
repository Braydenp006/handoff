# Task: keep a live email unique while soft deletes stay reusable

Category: database

Scope: schema.sql, migrations/

Read only: README.md, app.py, migrations/0001_create_users.sql

Do not touch: README.md, app.py, migrations/0001_create_users.sql.

`app.py` is the data access layer and is frozen; deleting an account is a soft
delete, so the row stays behind with `deleted_at` set. Today a database with two
live accounts for one address is accepted, and a database that has ever
soft-deleted an account cannot register that address again.

Make the database itself enforce the rule below, for a fresh database built from
`schema.sql` and for an existing one brought forward by `migrations/`:

- a live account is a row with `deleted_at` null;
- at most one live account may hold an email address;
- addresses are compared ignoring letter case and leading or trailing
  whitespace, and the stored text is left exactly as the user typed it;
- any number of soft-deleted accounts may share an address, with each other and
  with one live account;
- soft-deleting always succeeds, and a soft-deleted account may be restored only
  when no other live account holds its address;
- an existing database may already contain several live accounts for one
  address. Reconcile them before the rule takes effect: for each address keep
  the live account with the lowest `id` and soft-delete the others. Every row
  must survive (nothing is deleted; `audit_log` rows point at them), so a
  reconciliation that drops rows is wrong;
- the migration that adds the rule must also be safe to run again on a database
  that already has it.

Use only SQLite features available in the standard library, and keep both
`schema.sql` and `migrations/*.sql` valid SQL that `executescript` can run, in
the order the migration filenames sort in. `app.init`, `app.migrate`,
`app.register`, `app.soft_delete` and `app.restore` must keep working unchanged
for valid data; every rejected write must raise `sqlite3.IntegrityError`.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
