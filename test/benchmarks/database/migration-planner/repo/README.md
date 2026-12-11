# migrate

## The manifest

`migration.load(text)` reads one migration per line:

    0001_users:
    0002_orders: 0001_users
    0003_drop_legacy: 0001_users, 0002_orders !irreversible

The id comes before the first `:`, the dependencies after it, separated by
commas (spaces around ids are ignored, an empty list is fine), and a line that
ends in `!irreversible` marks the migration as one that cannot be reverted.
Blank lines and lines whose first non-space character is `#` are skipped. A
line without `:` or with an empty id or dependency is
`PlanError("syntax", <line number from 1>)`. It returns a list of
`Migration(id, depends_on, irreversible)` in file order.

## Planning

`plan.upgrade(migrations, applied, target=None)` lists the ids to apply, in
order: `target` and everything it depends on, directly or not (every
migration when `target` is None), minus what is already `applied`. A
migration comes after all of its dependencies; when several are ready at once,
the smallest id (plain string order) goes first.

`plan.downgrade(migrations, applied, target)` lists the applied ids to revert so
that `target` stays applied and nothing that depends on it, directly or not,
does. A migration is reverted before everything it depends on; when several
are ready at once, the largest id goes first. If any of them is irreversible,
nothing is planned: `PlanError("irreversible", <smallest such id>)`.

## Errors

`errors.PlanError(kind, detail)` has `.kind` and `.detail`. Both functions check
the whole list, in this order, and raise the first problem found:

1. `duplicate`: an id appears twice; detail is the smallest duplicated id.
2. `unknown`: a dependency names no migration; detail is the smallest id of a
   migration with such a dependency. A `target` that is not a migration is
   `unknown` with the target as detail.
3. `cycle`: detail is the sorted list of every id that can reach itself
   through its dependencies (a migration that depends on itself included).
4. `inconsistent`: an applied id is not a migration, or an applied migration
   has a dependency that is not applied; detail is the smallest such applied id.
