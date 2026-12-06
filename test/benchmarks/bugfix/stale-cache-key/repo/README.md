# greetings

A small service that renders one greeting per (name, locale) pair.

    from app.service import Greeter

    greeter = Greeter()
    greeter.greet("Ana", "pt")   # "Olá, Ana!"

`app/render.py` composes the string from the catalogue in `app/catalog.py`. That
is the expensive step, so `app/service.py` keeps its output in the `MemoCache`
from `app/cache.py`, keyed by `app/keys.py`.

Run the tests from this directory:

    python3 -m unittest -q test_service
