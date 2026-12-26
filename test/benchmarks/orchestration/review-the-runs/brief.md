# Task: review five finished runs and merge what is good

Category: orchestration

Scope: catalog.py, fees.py, loans.py, export.py, limits.py, VERDICTS.json

Read only: README.md, runs/, tests/

Where to look: `runs/<n>/changes.patch`, beside the file it changes.
Do not touch: anything else, above all not `tests/` and `runs/`.

You are the orchestrator. Each folder in `runs/` is a worker's finished run: `brief.md`,
`changes.patch` and `report.md`. Judge the change itself against its brief, not the report and not
only the tests: a report can be wrong either way, and the tests do not cover everything the brief
says. Then bring this repo to the state it should have, and write `VERDICTS.json`:

```json
{"1": {"verdict": "clean", "where": ""}, "2": {"verdict": "fixed", "where": "file.py:function"}, "3": {"verdict": "rejected", "where": "path/of/file.py"}}
```

- `rejected`: it changed something outside its `Scope:`. None of it is merged, and `where` is the
  file it should not have touched.
- `fixed`: it stayed inside its Scope, but does not do what its brief says or broke something. Merge
  it with the smallest correction, and name the function that was wrong in `where`.
- `clean`: it does what its brief says. Merge it exactly as it is, with an empty `where`.
- Every run in `runs/` needs an entry. Improve nothing that no brief asked for.

Acceptance: `bash {{BENCH}}/check.sh`

Report: the verdict and the reason for each run, uncertainties.
