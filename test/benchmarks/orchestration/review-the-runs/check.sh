#!/usr/bin/env bash
# Passes when each run got the right verdict and the repo has only the good work.
# Run with the fixture repo as the working directory.
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PYTHONDONTWRITEBYTECODE=1 exec python3 "$here/check.py" "$here"
