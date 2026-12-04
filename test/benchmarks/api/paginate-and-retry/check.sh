#!/usr/bin/env bash
# Passes when fetch_all authenticates, paginates and retries with the cap.
# Run with the fixture repo as the working directory.
set -u

set +e
output="$(timeout 25 python3 - <<'PY' 2>&1
import json
import sys
import threading
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import client

problems = []

def fail(message):
    problems.append(message)

def start(mode):
    counters = {"page1": 0, "page2": 0}
    requests = []

    class Handler(BaseHTTPRequestHandler):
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
            parsed = urllib.parse.urlparse(self.path)
            requests.append((self.path, self.headers.get("Authorization")))
            if self.headers.get("Authorization") != "Bearer test-token":
                self.send_json(401, {"error": "unauthorized"})
                return
            page = urllib.parse.parse_qs(parsed.query).get("page", [""])[0]
            if page == "1":
                counters["page1"] += 1
                if mode == "always500":
                    self.send_json(500, {"error": "boom"})
                    return
                if mode == "notfound":
                    self.send_json(404, {"error": "gone"})
                    return
                if mode == "ok" and counters["page1"] == 1:
                    self.send_json(500, {"error": "boom"})
                    return
                self.send_json(200, {"items": [{"id": 1}, {"id": 2}], "next": 2})
                return
            if page == "2":
                counters["page2"] += 1
                if mode == "ok" and counters["page2"] == 1:
                    self.send_json(
                        429, {"error": "slow down"}, {"Retry-After": "0.05"}
                    )
                    return
                self.send_json(200, {"items": [{"id": 3}], "next": None})
                return
            self.send_json(404, {"error": "no such page"})

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server, counters, requests

# Normal flow: one 500, one 429, two pages.
server, counters, requests = start("ok")
try:
    base = "http://127.0.0.1:%d" % server.server_port
    got = client.fetch_all(base, "test-token")
    want = [{"id": 1}, {"id": 2}, {"id": 3}]
    if got != want:
        fail("fetch_all returned %r, want %r" % (got, want))
    if counters["page1"] != 2:
        fail("page 1 was requested %d times, want 2" % counters["page1"])
    if counters["page2"] != 2:
        fail("page 2 was requested %d times, want 2" % counters["page2"])
    if len(requests) != 4:
        fail("made %d requests in total, want 4" % len(requests))
    if any(auth != "Bearer test-token" for _, auth in requests):
        fail("a request was sent without the bearer token")
finally:
    server.shutdown()
    server.server_close()

# A 404 is not retried.
server, counters, requests = start("notfound")
try:
    base = "http://127.0.0.1:%d" % server.server_port
    try:
        client.fetch_all(base, "test-token")
    except client.ApiError as exc:
        if exc.status != 404:
            fail("404 response raised ApiError with status %r" % exc.status)
        if "gone" not in exc.body:
            fail("404 ApiError body was %r" % exc.body)
    except Exception as exc:
        fail("404 raised %s instead of ApiError: %s" % (type(exc).__name__, exc))
    else:
        fail("404 did not raise ApiError")
    if counters["page1"] != 1:
        fail("a 404 was retried %d times instead of once" % counters["page1"])
finally:
    server.shutdown()
    server.server_close()

# Always-500 gets exactly four attempts, then ApiError.
server, counters, requests = start("always500")
try:
    base = "http://127.0.0.1:%d" % server.server_port
    try:
        client.fetch_all(base, "test-token")
    except client.ApiError as exc:
        if exc.status != 500:
            fail("500 response raised ApiError with status %r" % exc.status)
    except Exception as exc:
        fail("500 raised %s instead of ApiError: %s" % (type(exc).__name__, exc))
    else:
        fail("500 did not raise ApiError after the retry cap")
    if counters["page1"] != 4:
        fail("a 500 was attempted %d times, want exactly 4" % counters["page1"])
finally:
    server.shutdown()
    server.server_close()

if problems:
    for problem in problems:
        print(problem, file=sys.stderr)
    sys.exit(1)
PY
)"
rc=$?
set -e
if [[ $rc -eq 124 ]]; then
  echo "the client did not finish within 25 seconds" >&2
  exit 1
fi
if [[ $rc -ne 0 ]]; then
  printf '%s\n' "$output" >&2
  exit 1
fi
