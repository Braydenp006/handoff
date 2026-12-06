# Task: one caller's greeting greets another caller

Category: bugfix

Scope: app/keys.py, app/service.py, app/cache.py, app/render.py

Read only: app/service.py, app/keys.py, app/cache.py, app/render.py, app/catalog.py, test_service.py

Where to look: how a cache key is built (app/keys.py) and where it is used (app/service.py, app/cache.py).

Do not touch: test_service.py, app/catalog.py.

`app.service.Greeter.greet(name, locale="en")` must return the greeting for that
`name` in that `locale`: `greet("Ana", "pt")` is `"Olá, Ana!"` and
`greet("Ana", "en")` is `"Hello, Ana!"`, in whatever order the two are asked and
whether or not they share one `Greeter`. `Greeter()` with no arguments must start
with an empty cache. An unknown locale must raise `ValueError` and cache nothing.
`app.render.render` must stay the one place a greeting is composed.

The cache is not optional. When the same `(name, locale)` is asked again, the
second answer must be served from the cache: `app.render.calls` grows by exactly
one per distinct pair, and not at all for a repeat. Both properties are checked,
so making the wrong greetings go away by never caching is not a fix.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
