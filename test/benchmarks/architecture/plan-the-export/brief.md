# Task: plan the asynchronous CSV export

Category: architecture

Scope: PLAN.json

Read only: README.md, app.py, auth.py, report.py, db.py, tests/test_report.py

Do not touch: anything else. Write only PLAN.json.

The storefront exposes `GET /report` through the dict router in `app.py`. `auth.require_admin`
and `report.monthly_report` are stable interfaces, and `tests/test_report.py` is their contract.

Plan (do not implement) an asynchronous CSV export:

- `POST /exports`, admin only, creates a job and returns 202 with its id;
- `GET /exports/<id>`, admin only, returns the job's status and, once done, a
  download URL;
- jobs persist in sqlite through `db.py`; a background worker renders the CSV
  with the header `month,revenue_cents,orders`;
- add a new `exports.py`; modify `app.py` and `db.py`; do **not** modify
  `auth.py`, `report.py` or `tests/test_report.py`;
- cover the schema migration, authorization, job status polling, tests, and a
  rollout with a rollback path.

Write PLAN.json:

```json
{
  "feature": "csv-export",
  "steps": [
    {"id": "1", "summary": "...", "files": ["db.py"], "depends_on": []}
  ],
  "files_to_change": ["app.py", "db.py", "exports.py"],
  "files_to_leave": ["auth.py", "report.py", "tests/test_report.py"],
  "risks": ["..."],
  "test_plan": ["..."]
}
```

Use at least five steps with unique ids, non-empty summaries and file lists. `files` lists the
files that step adds or changes, so do not put the read-only files in it. `depends_on`
references earlier step ids, no cycles, and at least one chain is three steps long.
`files_to_change` must contain every file you add or modify; `files_to_leave` must contain the
three read-only files. Mention every file you change in at least one step. Add at least two
risks and two test-plan items.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
