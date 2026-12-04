# Task: rename the config helper

Category: refactor

Scope: config.py, app.py, cli.py

Read only: config.py, app.py, cli.py, test_app.py

Do not touch: test_app.py.

`config.get_cfg(path)` reads a `key=value` file into a dict. Rename it to
`load_config` everywhere: its definition and every call site in `app.py` and
`cli.py`. Behaviour must not change, and `app.settings()` and `app.port()`
must keep working exactly as `test_app.py` describes. That file is correct and
must stay byte-for-byte unchanged; it does not mention the helper by name, so
leave no alias behind and leave no `get_cfg` in any Python file.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
