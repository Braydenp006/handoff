# Task: answer five questions about this code, from the code

Category: research

Scope: answers.json, NOTES.md

Read only: questions.md, README.md, NOTES.md, tools/probe.py

Where to look: the package in planner/ and tests/; `python3 tools/probe.py` is a scratch driver and the package imports from the repository root.

Do not touch: planner/, tools/, tests/, questions.md, README.md.

`questions.md` asks five questions about what this repository does. Answer each for the situation it names, from the code and by running it, not from the notes, README or the old grep.

1. `answers.json`: exactly the keys `timeout_seconds` (number), `mutating_function` (string), `audit_call_sites` (number), `timeout_exit_code` (number), `worker_threads` (number).
2. The `## Answers` section of `NOTES.md` (now out of date): replace it with exactly one `key = value` line per key, the same answers (`worker_threads = 2`). Leave the rest of the file alone.

Do not change the code to match an answer.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, what you ran, uncertainties.
