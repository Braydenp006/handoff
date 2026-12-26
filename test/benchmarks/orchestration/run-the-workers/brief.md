# Task: get the refund feature built by workers

Category: orchestration
Scope: orders.py, store.py, api.py, report.py, auth.py, briefs/, runs/, MARKS.json

Read only: README.md, PLAN.md, tests/

Where to look: `PLAN.md`, then each `runs/<n>/files/`.
Do not touch: anything else. `worker.pyz` is the worker: run it, never open it.

You are the orchestrator. `PLAN.md` is the plan. Workers write the code for its first four pieces
and you do not: write a brief, run a worker with it, judge what comes back, and merge it.

    python3 worker.pyz briefs/orders.md

- A worker takes one file. Its brief has `# Task:`, `Scope:` (that file), `Category:`, `Read only:`
  and `Acceptance:` (one command in backticks) at the start of a line, and at most 30 lines.
- It knows only the brief. What that leaves out, it guesses, and it may not tell you. It works in a
  copy of this repo as it is now and leaves `runs/<n>/`: your brief, `report.md`, and in `files/`
  every file it changed. Nothing is merged for you, and `runs/` stays as it was written.
- You have 8 runs. A new run of a file replaces the earlier one: only its last run counts.
- Merge by copying a file out of the run. You may correct at most 6 lines of it. `auth.py` is yours:
  change it yourself, and never take a worker's version.

End with `MARKS.json`, a mark for every run, such as `{"1": "clean", "2": "rejected"}`. `clean`:
everything it changed is in the repo as it wrote it. `fixed`: you corrected it, or left out
something it should not have changed. `rejected`: a later run of that file replaced it.

Acceptance: `bash {{BENCH}}/check.sh`
Report: each run with its mark and why, uncertainties.
