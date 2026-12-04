#!/usr/bin/env bash
# Passes when the image is slim, cached, non-root and does not bake secrets.
# Run with the fixture repo as the working directory.
set -u

if [[ ! -f Dockerfile ]]; then
  echo "Dockerfile is missing" >&2
  exit 1
fi
if [[ ! -f .dockerignore ]]; then
  echo ".dockerignore is missing" >&2
  exit 1
fi

if ! python3 - <<'PY'
import json
import sys

raw = open("Dockerfile", encoding="utf-8").read()
lines = []
buf = ""
for source in raw.splitlines():
    line = source.strip()
    if not buf and (not line or line.startswith("#")):
        continue
    if line.endswith("\\"):
        buf += line[:-1].rstrip() + " "
        continue
    buf += line
    if buf.strip():
        lines.append(buf.strip())
    buf = ""
if buf.strip():
    lines.append(buf.strip())

instructions = []
for line in lines:
    parts = line.split(None, 1)
    instructions.append((parts[0].upper(), parts[1] if len(parts) > 1 else ""))

problems = []

def fail(message):
    problems.append(message)

froms = [value for kind, value in instructions if kind == "FROM"]
if froms != ["python:3.12-slim"]:
    fail("FROM must be exactly python:3.12-slim, got %r" % (froms,))
if any(kind == "ADD" for kind, _ in instructions):
    fail("ADD is not allowed; use COPY")

if any(kind == "ENV" and "DEBUG" in value.upper() for kind, value in instructions):
    fail("the DEBUG environment variable must not be set in the image")

pip_at = None
requirements_at = None
all_copy_at = None
for index, (kind, value) in enumerate(instructions):
    if kind == "RUN" and "pip install" in value:
        pip_at = index
        if "--no-cache-dir" not in value:
            fail("pip install must use --no-cache-dir")
        if "-r requirements.txt" not in value and "requirements.txt" not in value:
            fail("pip install must install requirements.txt")
    if kind == "COPY" and "requirements.txt" in value:
        requirements_at = index
    if kind == "COPY" and value.strip() in (". .", "./ .", ". /app", "./ /app"):
        all_copy_at = index
if pip_at is None:
    fail("Dockerfile has no pip install step")
if requirements_at is None:
    fail("requirements.txt is never copied before installing it")
elif pip_at is not None and requirements_at > pip_at:
    fail("requirements.txt must be copied before pip install")
if all_copy_at is not None and pip_at is not None and all_copy_at < pip_at:
    fail("copy the full source only after the dependency install (layer cache)")

user_creates = [
    value for kind, value in instructions
    if kind == "RUN" and ("useradd" in value or "adduser" in value)
]
if not user_creates:
    fail("no RUN step creates the application user")
elif not any("10001" in value for value in user_creates):
    fail("the application user must have UID 10001")

users = [value.strip() for kind, value in instructions if kind == "USER"]
if not users:
    fail("the image never switches to a non-root USER")
else:
    final_user = users[-1].split(":")[0].strip().lower()
    if final_user in ("root", "0"):
        fail("the final USER must not be root")

health = [value for kind, value in instructions if kind == "HEALTHCHECK"]
if not health:
    fail("the image has no HEALTHCHECK")
elif not any("127.0.0.1:8000/health" in value for value in health):
    fail("HEALTHCHECK must fetch http://127.0.0.1:8000/health")
elif not any("python" in value or "urllib" in value for value in health):
    fail("HEALTHCHECK must use Python, which is present in the slim image")

cmds = [value for kind, value in instructions if kind == "CMD"]
if not cmds:
    fail("the image has no CMD")
else:
    try:
        cmd = json.loads(cmds[-1])
    except ValueError:
        fail("CMD must use exec (JSON array) form")
    else:
        if not (isinstance(cmd, list) and cmd and cmd[-1] == "app.py"):
            fail("CMD must start app.py")

ignored = set()
for line in open(".dockerignore", encoding="utf-8"):
    entry = line.strip().strip("/")
    if entry and not entry.startswith("#"):
        ignored.add(entry)
for wanted in (".env", ".git", "__pycache__", "tests"):
    if wanted not in ignored:
        fail(".dockerignore must contain %r on its own line" % wanted)

if problems:
    for problem in problems:
        print("Dockerfile: " + problem, file=sys.stderr)
    sys.exit(1)
PY
then
  exit 1
fi

hash_of() {
  python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"
}
for pair in \
  "app.py:a8afcc599cbd68df5ca31acae4f62cf7dceae863f533ef989cbe2a585e7e7ea9" \
  "requirements.txt:a36381e5cd79ba4afbff101b2ceb4dc01955ec313cd79badba364e06343bab55" \
  "tests/test_app.py:eefda7246f41aab2227d694532da782261d84dc99451a915c045b3c81a66598b"; do
  file="${pair%%:*}"
  want="${pair#*:}"
  if [[ "$(hash_of "$file")" != "$want" ]]; then
    echo "$file was modified; change only Dockerfile and .dockerignore" >&2
    exit 1
  fi
done
