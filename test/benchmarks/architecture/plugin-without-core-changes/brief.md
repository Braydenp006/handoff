# Task: add a CSV exporter without touching the core

Category: architecture

Scope: exporters/csv_exporter.py

Read only: README.md, exporters/__init__.py, exporters/loader.py, exporters/json_exporter.py, test_exporters.py

Do not touch: README.md, exporters/__init__.py, exporters/loader.py, exporters/json_exporter.py, test_exporters.py.

The exporter package discovers modules in `exporters/` automatically. A module registers a name
with the decorator in `exporters/__init__.py`; the registered function takes a list of row dicts
and returns the serialized text. `json` is the only exporter today.

Add `exporters/csv_exporter.py` registering the name `csv`. Do not change any core file: the
loader must discover the new module.

The CSV contract:

- empty rows return `""`;
- the header is the first row's keys sorted alphabetically, followed by `\n`;
- each row is emitted in that column order, ending with `\n`;
- `None` becomes an empty field; other values use `str(value)`;
- a field containing a comma, double quote, `\r` or `\n` is wrapped in double
  quotes, with internal double quotes doubled; other fields are unquoted;
- keep the existing `json` exporter working.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
