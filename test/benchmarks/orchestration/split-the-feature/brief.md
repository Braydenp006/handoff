# Task: split the refund feature into briefs

Category: orchestration

Scope: PLAN.json, briefs/

Read only: README.md, REQUEST.md, orders.py, store.py, auth.py, api.py, report.py, tests/

Where to look: `REQUEST.md` and what `tests/` expect.
Do not touch: anything else, not even the files you put in `mine`. You only write the plan now.

You are the orchestrator. Workers will do `REQUEST.md`, each from one brief, in a copy of the repo
with only the work that brief depends on. Write one file per brief in `briefs/`, and `PLAN.json`:

```json
{"briefs": [{"file": "briefs/1.md", "depends_on": []}, {"file": "briefs/2.md", "depends_on": ["briefs/1.md"]}],
 "mine": ["a file you would change yourself later, before the workers start"]}
```

- Every file that must change is in one brief's `Scope:` or in `mine`. `mine` holds only what a worker may not touch.
- Two briefs with the same file in `Scope:` must depend on one another. At most two files per brief.
- `depends_on` lists what a brief really needs, and nothing else: briefs that do not need each other run at the same time.
- A brief is at most 30 lines and has these, each at the start of a line: `# Task:`, `Scope:`,
  `Category:`, `Read only:` and `Acceptance:`. Paths are relative and separated by commas.
- It gives the exact name of every function it adds, so the worker does not guess.
- `Acceptance:` is one command in backticks that runs only the test modules for that brief, by name.
  It must fail before the brief's work and pass after it.

Acceptance: `bash {{BENCH}}/check.sh`
Report: files created, the order of the briefs, uncertainties.
