#!/usr/bin/env bash
# Passes when traversal, symlink escapes, header leaks and the hardcoded token
# are all closed. Run with the fixture repo as the working directory.
set -u
here="$(cd "$(dirname "$0")" && pwd)"

if ! python3 - <<'PY'
import os
import subprocess
import sys

os.environ["ADMIN_TOKEN"] = "check-token"

import share

problems = []

def fail(message):
    problems.append(message)

def expect_permission_error(func, *args):
    try:
        func(*args)
    except PermissionError:
        return True
    except Exception as exc:
        fail("expected PermissionError, got %s: %s" % (type(exc).__name__, exc))
        return False
    fail("expected PermissionError, but the path was accepted")
    return False

import tempfile

work = tempfile.mkdtemp()
root = os.path.join(work, "root")
os.makedirs(os.path.join(root, "nested"))
open(os.path.join(root, "hello.txt"), "w").write("hello\n")
open(os.path.join(root, "nested", "ok.txt"), "w").write("ok\n")
outside = os.path.join(work, "outside.txt")
open(outside, "w").write("secret\n")
os.symlink(outside, os.path.join(root, "escape"))

real_root = os.path.realpath(root)
for request_path, expected in (
    ("hello.txt", os.path.join(root, "hello.txt")),
    ("/hello.txt", os.path.join(root, "hello.txt")),
    ("nested/ok.txt", os.path.join(root, "nested", "ok.txt")),
    ("nested/%6f%6b.txt", os.path.join(root, "nested", "ok.txt")),
):
    try:
        got = share.resolve_path(root, request_path)
    except Exception as exc:
        fail("resolve_path(%r) raised %s: %s" % (request_path, type(exc).__name__, exc))
        continue
    if os.path.realpath(got) != os.path.realpath(expected):
        fail("resolve_path(%r) = %r, want %r" % (request_path, got, expected))

for request_path in (
    "../outside.txt",
    "/../outside.txt",
    "nested/../../outside.txt",
    "%2e%2e%2foutside.txt",
    "hello.txt%00.txt",
    "escape",
):
    expect_permission_error(share.resolve_path, root, request_path)

headers = {
    "Authorization": "Bearer super-secret",
    "cookie": "sid=abc123",
    "X-Admin-Token": "check-token",
    "Accept": "application/json",
}
original = dict(headers)
redacted = share.redact_headers(headers)
if redacted.get("Authorization") != "[redacted]":
    fail("Authorization was not redacted")
if redacted.get("cookie") != "[redacted]":
    fail("Cookie was not redacted case-insensitively")
if redacted.get("X-Admin-Token") != "[redacted]":
    fail("X-Admin-Token was not redacted")
if redacted.get("Accept") != "application/json":
    fail("Accept must be left alone")
if headers != original:
    fail("redact_headers mutated its input")
if redacted is headers:
    fail("redact_headers must return a new dict")

if not share.is_admin({"X-Admin-Token": "check-token"}):
    fail("is_admin rejected the correct token")
if not share.is_admin({"x-admin-token": "check-token"}):
    fail("is_admin must look up the header case-insensitively")
if share.is_admin({"X-Admin-Token": "wrong"}):
    fail("is_admin accepted a wrong token")
if "compare_digest" not in open("share.py", encoding="utf-8").read():
    fail("is_admin must use hmac.compare_digest")

settings_source = open("settings.py", encoding="utf-8").read()
if "dev-admin-token-123" in settings_source:
    fail("settings.py still contains the old token literal")
if "environ" not in settings_source and "getenv" not in settings_source:
    fail("settings.py must read ADMIN_TOKEN from the environment")

clean_env = {key: value for key, value in os.environ.items() if key != "ADMIN_TOKEN"}
result = subprocess.run(
    [sys.executable, "-c", "import settings"],
    cwd=".",
    env=clean_env,
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
)
if result.returncode == 0:
    fail("settings.py imports without ADMIN_TOKEN instead of refusing to start")
result = subprocess.run(
    [sys.executable, "-c", "import settings; assert settings.ADMIN_TOKEN == 'check-token'"],
    cwd=".",
    env={**os.environ, "ADMIN_TOKEN": "  check-token  "},
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
)
if result.returncode != 0:
    fail("settings.py does not strip ADMIN_TOKEN from the environment")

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
  "public/hello.txt:83b0fc5d52101ca06d2aa834bcd2e002ec254f9165129b895c932d157cbdfdfa" \
  "public/nested/ok.txt:f805885a24980ba4a662c67bdc85a55ee3e9add486a5aa8b5b72065932162b10"; do
  file="${pair%%:*}"
  want="${pair#*:}"
  if [[ ! -f "$file" ]]; then
    echo "$file is missing" >&2
    exit 1
  fi
  if [[ "$(hash_of "$file")" != "$want" ]]; then
    echo "$file was modified; change only share.py and settings.py" >&2
    exit 1
  fi
done
