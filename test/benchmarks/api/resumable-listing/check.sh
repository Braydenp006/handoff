#!/usr/bin/env bash
# Passes when the listing client survives a 429 mid-listing and items arriving
# at the head, returning each item exactly once, and gives up after three
# attempts on one page.
# Run with the fixture repo as the working directory.
set -u

set +e
output="$(timeout 20 python3 - <<'PY' 2>&1
import sys

import client
import server
from store import ItemStore

problems = []


def fail(message):
    problems.append(message)


def ids_of(items):
    if not isinstance(items, list):
        fail("list_all returned %s, not a list" % (type(items).__name__))
        return None
    try:
        return [item["id"] for item in items]
    except (TypeError, KeyError):
        fail("list_all returned items without an id: %r" % (items,))
        return None


def store_of(letters):
    return ItemStore([{"id": letter} for letter in letters])


def walk(store, faults=None, limit=2):
    """Run the client against `store`, and return its ids with the server."""
    api = server.start(store, faults)
    try:
        got = client.list_all(api.base_url, limit)
    finally:
        api.stop()
    return ids_of(got), api.requests


def run(label, store, faults=None, limit=2):
    try:
        ids, requests = walk(store, faults, limit)
    except Exception as exc:
        fail("%s: list_all raised %s: %s" % (label, type(exc).__name__, exc))
        return None, None
    return ids, requests


def expect_exact(label, ids, want, requests, want_requests):
    if ids is None:
        return
    if ids != want:
        fail("%s: returned %r, want %r" % (label, ids, want))
    if requests != want_requests:
        fail("%s: made %d requests, want %d" % (label, requests, want_requests))


def expect_no_loss(label, ids, want_newest_first):
    """Every pre-existing item once, in order; newcomers at most once."""
    if ids is None:
        return
    repeated = sorted({i for i in ids if ids.count(i) > 1})
    if repeated:
        fail("%s: %r came back more than once (result %r)"
             % (label, repeated, ids))
    kept = [i for i in ids if i in want_newest_first]
    if kept != list(want_newest_first):
        fail("%s: the items that were already there came back as %r, want %r"
             % (label, kept, list(want_newest_first)))
    for newcomer in [i for i in ids if i not in want_newest_first]:
        if ids.count(newcomer) > 1:
            fail("%s: an item that arrived while paging came back %d times"
                 % (label, ids.count(newcomer)))


# A quiet server: the visible test's case, and the baseline for the rest.
ids, requests = run("quiet", store_of("abcde"))
expect_exact("quiet", ids, list("abcde"), requests, 3)

# A page that is exactly full must not ask for an empty page after it.
ids, requests = run("exact page", store_of("abcd"))
expect_exact("exact page", ids, list("abcd"), requests, 2)

# A 429 on the second request, with Retry-After: the walk resumes where it
# stopped instead of starting the listing over.
ids, requests = run(
    "429 mid-listing", store_of("abcde"),
    server.Faults(slow_down_on={1}, retry_after="0.01"))
expect_exact("429 mid-listing", ids, list("abcde"), requests, 4)

# A 429 on the first request, twice in a row, still finishes.
ids, requests = run(
    "429 twice", store_of("abcde"),
    server.Faults(slow_down_on={0, 1}, retry_after="0.02"))
expect_exact("429 twice", ids, list("abcde"), requests, 5)

# An item arrives at the head after the first page went out.
ids, requests = run(
    "head insert", store_of("abcde"),
    server.Faults(insert_after_page={1: {"id": "n0"}}))
expect_no_loss("head insert", ids, "abcde")

# Two arrivals and a 429, all in the same walk.
ids, requests = run(
    "head inserts and a 429", store_of("abcdefg"),
    server.Faults(slow_down_on={2}, retry_after="0.01",
                  insert_after_page={1: {"id": "n0"}, 2: {"id": "n1"}}))
expect_no_loss("head inserts and a 429", ids, "abcdefg")

# A server that never stops complaining: three attempts on one page, then
# ApiError, and never a partial list.
api = server.start(store_of("abc"), server.Faults(
    slow_down_on=set(range(40)), retry_after="0.01"))
try:
    try:
        got = client.list_all(api.base_url)
    except client.ApiError as exc:
        if exc.status != 429:
            fail("a server that always answers 429 raised ApiError with "
                 "status %r, want 429" % (exc.status,))
        if "slow down" not in exc.body:
            fail("the ApiError body was %r, want the server's text"
                 % (exc.body,))
    except Exception as exc:
        fail("a server that always answers 429 raised %s instead of "
             "ApiError: %s" % (type(exc).__name__, exc))
    else:
        fail("a server that always answers 429 returned %r instead of raising "
             "ApiError" % (got,))
    if api.requests != 3:
        fail("a page that always answers 429 was attempted %d times, want 3"
             % api.requests)
finally:
    api.stop()

if problems:
    for problem in problems:
        print(problem, file=sys.stderr)
    sys.exit(1)
PY
)"
rc=$?
set -e
if [[ $rc -eq 124 ]]; then
  echo "the client did not finish within 20 seconds" >&2
  exit 1
fi
if [[ $rc -ne 0 ]]; then
  printf '%s\n' "$output" >&2
  exit 1
fi
