# Task: review the rates-page refactor

Category: review

Scope: `findings.json` in the repo root. Nothing else.

Read only: `change.diff`, `README.md`, and the modules it touches.

Where to look: the change in `change.diff` and the modules it edits in the repo root.

`change.diff` is a change already applied to this repo: the files you can open are its result, and `python3 -m unittest discover -s tests` passes on them. Review the change and report what is broken.

Write `findings.json` in the repo root:

```json
{"findings": [{"file": "ledger.py", "line": 42, "summary": "one line"}]}
```

- `file` is a path relative to the repo root; `line` is 1-based in the file as it is now.
- Report defects only: a wrong result, a crash, or a failure the caller is never told about. The change introduces four of them.
- Name at least three, each within two lines of the defect, and give each a one-line `summary`.
- Two constructs in this repo look wrong and are not: one would raise only if the code did not already guard it, the other catches and re-raises. Flagging either one fails the check, so do not report style, naming or anything you cannot tie to a wrong result.
- Leave the source files untouched; this is a review, not a fix.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files created, the findings, uncertainties.
