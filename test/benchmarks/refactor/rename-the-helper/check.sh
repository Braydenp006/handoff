#!/usr/bin/env bash
# Passes when get_cfg is gone, load_config exists and test_app.py is untouched.
# Run with the fixture repo as the working directory.
set -u

want_sha="493d1ad12bb9732ee7743a9359184be3194adafb07d9009f394591ccb3df7bed"
got_sha="$(sha256sum test_app.py | cut -d' ' -f1)"
if [[ "$got_sha" != "$want_sha" ]]; then
  echo "test_app.py was modified: rename the helper instead" >&2
  exit 1
fi
if ! grep -qE '^def load_config\(' config.py; then
  echo "config.py does not define load_config" >&2
  exit 1
fi
if grep -rn --include='*.py' 'get_cfg' . >/dev/null 2>&1; then
  echo "get_cfg is still referenced: rename it everywhere" >&2
  exit 1
fi
if ! python3 -m unittest -q test_app; then
  echo "the test suite fails" >&2
  exit 1
fi
