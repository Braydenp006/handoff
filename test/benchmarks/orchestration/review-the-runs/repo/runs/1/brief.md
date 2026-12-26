# Task: find books by title or author
Scope: catalog.py
Category: api
Read only: catalog.py, tests/test_catalog.py
Do not touch: anything outside Scope. Do not commit.

Add `search(text)`: every book with `text` in its title or author, whatever the case, in order of
title. Spaces around `text` don't count, and an empty text finds nothing.

Acceptance: `python3 -m unittest tests.test_catalog`
Report: files changed, tests run, uncertainties.
