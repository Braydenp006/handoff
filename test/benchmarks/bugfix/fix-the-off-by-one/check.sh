#!/usr/bin/env bash
# Passes when the off-by-one is gone and the test file was not edited.
# Run with the fixture repo as the working directory.
set -u
here="$(cd "$(dirname "$0")" && pwd)"

want_sha="948fe5ca800cc55a6bfb6c9e11c0bcf60d8647001b219f0596ff9f200aa98357"
got_sha="$(sha256sum test_paginate.py | cut -d' ' -f1)"
if [[ "$got_sha" != "$want_sha" ]]; then
  echo "test_paginate.py was modified: edit paginate.py instead" >&2
  exit 1
fi
if ! python3 -m unittest -q test_paginate; then
  echo "the test suite still fails" >&2
  exit 1
fi
