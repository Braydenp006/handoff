# Questions

Five questions about what the code in this repository does. Answer them by
reading and running the code, not by reading the notes.

1. `timeout_seconds` (integer) — With `FOO=fixture` in the environment and no
   `--timeout` given, how many seconds of budget does one job get from
   `config.resolve_timeout`?
2. `mutating_function` (function name only) — Which function changes the dict
   held in `state.RUNS` in place, instead of storing a new dict for the job or
   editing a copy of it?
3. `audit_call_sites` (integer) — How many places in `planner/` hold a call to
   `audit.hook` that can actually execute? Text inside docstrings, comments and
   unreachable code does not count.
4. `timeout_exit_code` (integer) — When a job raises `TimeoutExpired`, what exit
   code does the CLI return for the run?
5. `worker_threads` (integer) — How many worker threads start for a plan of six
   jobs when `--workers 8` is asked for?

Write the answers as `answers.json`:

```json
{"timeout_seconds": 0, "mutating_function": "", "audit_call_sites": 0,
 "timeout_exit_code": 0, "worker_threads": 0}
```
