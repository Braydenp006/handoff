# Task: make migration plans follow README.md

Category: database

Scope: migration.py, graph.py, plan.py

Read only: README.md, migration.py, graph.py, plan.py, errors.py, tests/test_plan.py

Where to look: `load` in migration.py, `ordered` in graph.py, `upgrade` and `downgrade` in plan.py.

Do not touch: errors.py, tests/, README.md.

The planner orders migrations in file order instead of by id, crashes on
comments and long chains, and `downgrade` just reverses the applied list.
README.md is the contract for the manifest, both plans and the errors.
- Both plans are deterministic: dependencies first (dependents first when
  reverting), ties broken by plain string order as README.md says.
- The four errors are checked over the whole list in README.md's order, with
  the exact detail it gives (for a cycle, every id that can reach itself).
- `downgrade` plans nothing when an irreversible migration would be reverted.
- Graphs of a few thousand migrations must work (no recursion limit).
- Keep `Migration`, `PlanError` and the three function signatures.
Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
