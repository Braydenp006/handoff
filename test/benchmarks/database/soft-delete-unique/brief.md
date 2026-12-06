# Task: keep a live email unique while soft deletes stay reusable

Category: database

Scope: schema.sql, migrations/

Read only: README.md, app.py, migrations/0001_create_users.sql

Where to look: the users table in schema.sql and the constraints added in migrations/.

Do not touch: README.md, app.py, migrations/0001_create_users.sql.

Make the database itself enforce this, for a fresh database from `schema.sql` and for an existing one
brought forward by `migrations/`:
- a live account is a row with `deleted_at` null, and at most one live account may hold an email address,
  compared ignoring case and leading or trailing whitespace; the stored text is left exactly as typed;
- any number of soft-deleted accounts may share an address, with each other and with one live account;
  soft-deleting always succeeds, and a soft-deleted account may be restored only when no other live
  account holds its address;
- an existing database may already hold several live accounts for one address: keep the live account
  with the lowest `id` and soft-delete the others, so every row survives (nothing is deleted; `audit_log` rows point at them);
- the migration that adds the rule must be safe to run again on a database that already has it.
- Use only standard-library SQLite and keep `schema.sql` and `migrations/*.sql` valid SQL that
  `executescript` can run, in the order the migration filenames sort in: `app.init`, `app.migrate`,
  `app.register`, `app.soft_delete` and `app.restore` keep working unchanged for valid data, and every
  rejected write raises `sqlite3.IntegrityError`.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
