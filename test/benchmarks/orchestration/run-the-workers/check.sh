#!/usr/bin/env bash
# Passes when the feature is right, workers wrote it, and each run got the right mark.
# Run with the fixture repo as the working directory.
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PYTHONDONTWRITEBYTECODE=1 exec timeout 120 python3 "$here/check.py" "$here"
