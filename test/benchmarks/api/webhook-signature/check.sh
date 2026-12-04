#!/usr/bin/env bash
# Passes when the signature covers the timestamp and the replay window.
# Run with the fixture repo as the working directory.
set -u

if ! python3 - <<'PY'
import hashlib
import hmac
import sys

import webhook

problems = []

def fail(message):
    problems.append(message)

def sign(payload, secret, timestamp):
    message = ("%d." % timestamp).encode() + payload
    return hmac.new(secret.encode(), message, hashlib.sha256).hexdigest()

secret = "whsec_test_secret"
payload = b'{"event":"order.paid","id":42}'
now = 1700000000
signature = sign(payload, secret, now)

def check(header, expected, label):
    try:
        got = webhook.verify(payload, header, secret, now)
    except Exception as exc:
        fail("%s raised %s: %s" % (label, type(exc).__name__, exc))
        return
    if got is not expected:
        fail("%s returned %r, want %r" % (label, got, expected))

check("t=%d,v1=%s" % (now, signature), True, "valid signature")
check("v1=%s,t=%d" % (signature, now), True, "fields in reverse order")
check("t=%d, v1=%s" % (now, signature), True, "space after comma")
check("t=%d,v0=ignored,v1=%s" % (now, signature), True, "unknown field")
check("t=%d,v1=deadbeef,v1=%s" % (now, signature), True, "second v1 matches")
check("t=%d,v1=%s,v1=deadbeef" % (now, signature), True, "first v1 matches")

check("t=%d,v1=%s" % (now - 300, sign(payload, secret, now - 300)), True, "exactly 300s old")
check("t=%d,v1=%s" % (now + 300, sign(payload, secret, now + 300)), True, "exactly 300s early")
check("t=%d,v1=%s" % (now - 301, sign(payload, secret, now - 301)), False, "301s old")
check("t=%d,v1=%s" % (now + 301, sign(payload, secret, now + 301)), False, "301s early")

wrong = sign(b"other", secret, now)
check("t=%d,v1=%s" % (now, wrong), False, "wrong payload")
check("t=%d,v1=%s" % (now, "0" * 64), False, "wrong signature")

for header in (
    "",
    "t=%d" % now,
    "v1=%s" % signature,
    "t=abc,v1=%s" % signature,
    "t=%d,v1" % now,
    "t=%d,v1=%s,nonsense" % (now, signature),
    "t=%d,v1=%s," % (now, signature),
):
    check(header, False, "malformed %r" % header)

try:
    got = webhook.verify(payload, "t=%d,v1=%s" % (now, signature), secret, now + 1000)
except Exception as exc:
    fail("stale signature raised %s: %s" % (type(exc).__name__, exc))
else:
    if got is not False:
        fail("a stale signature was accepted")

source = open("webhook.py", encoding="utf-8").read()
if "compare_digest" not in source:
    fail("verify must compare signatures with hmac.compare_digest")

if problems:
    for problem in problems:
        print(problem, file=sys.stderr)
    sys.exit(1)
PY
then
  exit 1
fi
