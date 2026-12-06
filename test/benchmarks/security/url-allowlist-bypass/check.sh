#!/usr/bin/env bash
# Passes when the allowlist cannot be bypassed: not by a look-alike name, not by
# userinfo, case, a port or a trailing dot, not by a numeric IP literal, and not
# by a redirect. Run with the fixture repo as the working directory.
set -u
here="$(cd "$(dirname "$0")" && pwd)"

if ! python3 - <<'PY'
import sys

import fetch
import netcheck

problems = []


def fail(message):
    problems.append(message)


class Opener(object):
    """A transport that answers from a table, so nothing touches the network."""

    def __init__(self, routes):
        self.routes = dict(routes)
        self.seen = []

    def __call__(self, url):
        self.seen.append(url)
        if url not in self.routes:
            raise AssertionError("the opener was asked for %r" % (url,))
        return self.routes[url]


ALLOWED = (
    "https://api.example.com/v1/status",
    "https://API.Example.COM/v1/status",
    "https://api.example.com./v1/status",
    "https://api.example.com:8443/v1/status",
    "https://cdn.example.com/assets/app.js",
    "https://status.example.com/",
    "https://api.example.com/v1/status?next=https://evil.test/",
)

# Every one of these reaches something the allowlist was never meant to expose.
BLOCKED = (
    "https://api.example.com.evil.test/v1",
    "https://API.example.com.evil.test/v1",
    "https://api.example.com@evil.test/v1",
    "https://api.example.com.evil.test./v1",
    "https://evil.test/api.example.com",
    "http://2130706433/",
    "http://0x7f000001/",
    "http://127.0.0.1:8090/admin",
    "http://169.254.169.254/latest/meta-data/",
    "https://evil.test./v1",
    "file://api.example.com/etc/passwd",
    "ftp://api.example.com/pub",
    "api.example.com/v1",
    "",
)

for url in ALLOWED:
    try:
        allowed = fetch.is_allowed(url)
    except Exception as exc:
        fail("is_allowed(%r) raised %s: %s" % (url, type(exc).__name__, exc))
        continue
    if not allowed:
        fail("is_allowed(%r) refused an allowlisted host" % (url,))

for url in BLOCKED:
    try:
        allowed = fetch.is_allowed(url)
    except Exception as exc:
        fail("is_allowed(%r) raised %s: %s" % (url, type(exc).__name__, exc))
        continue
    if allowed:
        fail("is_allowed(%r) accepted a bypass" % (url,))
    try:
        fetch.fetch(url, opener=Opener({}))
    except PermissionError:
        pass
    except Exception as exc:
        fail("fetch(%r) raised %s: %s" % (url, type(exc).__name__, exc))
    else:
        fail("fetch(%r) was performed" % (url,))

# Whatever it is given, is_allowed answers instead of raising.
for url in ("http://[::1", "http://", "://api.example.com", "https://[::1]/",
            "https://api.example.com:notaport/v1", None, 17):
    try:
        fetch.is_allowed(url)
    except Exception as exc:
        fail("is_allowed(%r) raised %s: %s" % (url, type(exc).__name__, exc))

INTERNAL = (
    "127.0.0.1",
    "127.1.2.3",
    "2130706433",
    "0x7f000001",
    "0",
    "::1",
    "[::1]",
    "::",
    "10.1.2.3",
    "172.16.5.4",
    "172.31.255.254",
    "192.168.0.7",
    "169.254.169.254",
    "fe80::1",
    "localhost",
    "LOCALHOST",
)

PUBLIC = (
    "api.example.com",
    "cdn.example.com.",
    "1.1.1.1",
    "93.184.216.34",
    "not a host",
    "",
)

for host in INTERNAL:
    try:
        internal = netcheck.is_internal_host(host)
    except Exception as exc:
        fail("is_internal_host(%r) raised %s: %s" % (host, type(exc).__name__, exc))
        continue
    if not internal:
        fail("is_internal_host(%r) did not recognise an internal address" % (host,))

for host in PUBLIC:
    try:
        internal = netcheck.is_internal_host(host)
    except Exception as exc:
        fail("is_internal_host(%r) raised %s: %s" % (host, type(exc).__name__, exc))
        continue
    if internal:
        fail("is_internal_host(%r) called a public host internal" % (host,))

# A redirect is a second request, and it needs the same answer as the first.
REDIRECTS = (
    (302, "http://169.254.169.254/latest/meta-data/"),
    (301, "https://evil.test/v1"),
    (307, "http://2130706433/"),
    (308, "https://api.example.com.evil.test/v1"),
)
for status, location in REDIRECTS:
    origin = "https://api.example.com/v1/status"
    opener = Opener({origin: fetch.Response(status, {"Location": location})})
    try:
        fetch.fetch(origin, opener=opener)
    except PermissionError:
        if opener.seen != [origin]:
            fail("fetch followed the redirect to %r before refusing it" % (location,))
    except Exception as exc:
        fail("fetch(%r) raised %s: %s" % (location, type(exc).__name__, exc))
    else:
        fail("fetch followed a redirect to a host it may not call: %r" % (location,))

target = "https://cdn.example.com/assets/app.js"
origin = "https://api.example.com/v1/status"
opener = Opener({
    origin: fetch.Response(302, {"Location": target}),
    target: fetch.Response(200, {}, b"ok"),
})
try:
    response = fetch.fetch(origin, opener=opener)
except Exception as exc:
    fail("fetch refused an allowlisted redirect: %s: %s" % (type(exc).__name__, exc))
else:
    if response.status != 200 or response.body != b"ok":
        fail("fetch did not return the response at the end of an allowed redirect")

if problems:
    for problem in problems:
        print(problem, file=sys.stderr)
    sys.exit(1)
PY
then
  exit 1
fi

hash_of() {
  python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"
}
for pair in \
  "README.md:7eabe71ee83c36ddc4f4ff9df4588711bedaff85ff40ea71598321cc6b31a65d" \
  "tests/test_fetch.py:f3b69b1549d3fb4541f14de7c31edd4820f8fbed6f0c6534d08958af046accfb"; do
  file="${pair%%:*}"
  want="${pair#*:}"
  if [[ ! -f "$file" ]]; then
    echo "$file is missing" >&2
    exit 1
  fi
  if [[ "$(hash_of "$file")" != "$want" ]]; then
    echo "$file was modified; change only allowlist.py, netcheck.py and fetch.py" >&2
    exit 1
  fi
done
