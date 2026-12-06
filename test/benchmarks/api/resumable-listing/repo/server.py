"""An in-process fake of the listing API. See README.md for the wire format.

`start(store, faults)` returns a running server on 127.0.0.1; `stop()` shuts it
down. The server answers `GET /items`, and the `Faults` object says what it
should get wrong, and when.
"""

import json
import threading
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PAGE_SIZE_CAP = 10


class Faults:
    """The ways the fake server misbehaves.

    slow_down_on        request numbers, counting from 0, answered with a 429
    insert_after_page   served page number (from 1) -> an item pushed onto the
                        head of the store right after that page went out
    retry_after         the Retry-After header sent with a 429
    """

    def __init__(self, slow_down_on=(), insert_after_page=None,
                 retry_after="0.01"):
        self.slow_down_on = set(slow_down_on)
        self.insert_after_page = dict(insert_after_page or {})
        self.retry_after = retry_after


class Listing:
    """A running server: `base_url`, `requests` and `log` say what it saw."""

    def __init__(self, httpd, state):
        self._httpd = httpd
        self._state = state
        self._thread = threading.Thread(target=httpd.serve_forever, daemon=True)
        self._thread.start()

    @property
    def base_url(self):
        return "http://127.0.0.1:%d" % self._httpd.server_port

    @property
    def requests(self):
        return self._state["requests"]

    @property
    def log(self):
        return list(self._state["log"])

    def stop(self):
        self._httpd.shutdown()
        self._httpd.server_close()
        self._thread.join(timeout=5)


def start(store, faults=None):
    faults = faults or Faults()
    state = {"requests": 0, "pages": 0, "log": []}

    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, fmt, *args):
            pass

        def send_json(self, status, payload, headers=None):
            body = json.dumps(payload).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            for name, value in (headers or {}).items():
                self.send_header(name, value)
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            index = state["requests"]
            state["requests"] += 1
            state["log"].append(self.path)
            parsed = urllib.parse.urlparse(self.path)
            if parsed.path != "/items":
                self.send_json(404, {"error": "no such resource"})
                return
            if index in faults.slow_down_on:
                self.send_json(429, {"error": "slow down"},
                               {"Retry-After": faults.retry_after})
                return
            query = urllib.parse.parse_qs(parsed.query)
            try:
                limit = int(query.get("limit", ["2"])[0])
            except ValueError:
                self.send_json(400, {"error": "limit must be a number"})
                return
            limit = max(1, min(limit, PAGE_SIZE_CAP))
            after = query.get("after", [None])[0]
            offset = query.get("offset", [None])[0]
            if after is not None and offset is not None:
                self.send_json(400, {"error": "after and offset are exclusive"})
                return
            try:
                if offset is not None:
                    page, nxt = store.window(int(offset), limit)
                else:
                    page, nxt = store.after(after, limit)
            except (KeyError, ValueError):
                self.send_json(409, {"error": "no such cursor"})
                return
            state["pages"] += 1
            self.send_json(200, {"items": page, "next": nxt})
            pushed = faults.insert_after_page.pop(state["pages"], None)
            if pushed is not None:
                store.insert_at_head(pushed)

    httpd = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    httpd.daemon_threads = True
    return Listing(httpd, state)
