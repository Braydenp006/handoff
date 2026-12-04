# Task: report the real configuration precedence

Category: research

Scope: FINDINGS.json

Read only: README.md, config.py, settings.ini, demo.py

Do not touch: README.md, config.py, settings.ini, demo.py.

The README describes the intended precedence, but a refactor may have changed it. Determine what
`config.load` actually does for this exact scenario, then write FINDINGS.json:

- settings file `settings.ini`;
- environment: `APP_PORT=9100`, `APP_DEBUG=` (empty), `APP_CACHE_TTL=120`,
  `APP_DB_URL=postgres://env/db`;
- command line: `{"port": 0, "workers": 8, "db_url": ""}`;
- `env` is `os.environ` and `cli` is that dict.

For each of `port`, `debug`, `workers` and `db_url`, report:

```json
{"port": {"value": "9100", "source": "env"}}
```

`value` must be the exact runtime value **with its JSON type** (a number stays a number, a
string stays a string). `source` is the last layer that assigned it: `default`, `file`, `env` or
`cli`. Include exactly those four keys, each with exactly `value` and `source`.

Run the code and `demo.py`; do not trust the README. Do not edit any file other than
FINDINGS.json.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
