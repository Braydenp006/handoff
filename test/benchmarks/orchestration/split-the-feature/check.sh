#!/usr/bin/env bash
# Passes when PLAN.json and briefs/ split the feature so that each brief can be
# done and checked on its own. Run with the fixture repo as the working directory.
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PYTHONDONTWRITEBYTECODE=1 exec python3 "$here/check.py" "$here"
