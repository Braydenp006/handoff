# NOTES (last touched 2024-11)

Scratch notes from the last refactor. Nobody has re-read these against the code
since; they are what the old docs said at the time.

## Answers

timeout_seconds = 12
mutating_function = apply_defaults
audit_call_sites = 4
timeout_exit_code = 1
worker_threads = 8

## Why

- An unknown profile falls back to `standard`, so a job still gets 12 seconds of
  budget and a typo in FOO changes nothing.
- `apply_defaults` is the one that writes into `state.RUNS`.
- `grep -c 'audit.hook(' planner/*.py` finds four call sites.
- A run that ends badly exits 1, timeouts included.
- `--workers 8` starts eight threads, one per worker.
