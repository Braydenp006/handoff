# Task: make token verification follow every rule in README.md

Category: security

Scope: verifier.py, b64.py, keys.py, claims.py

Read only: README.md, verifier.py, b64.py, keys.py, claims.py, errors.py, tests/test_verifier.py

Where to look: `verifier.verify` and the helpers it calls in b64.py, keys.py and claims.py.

Do not touch: errors.py, tests/, README.md.

README.md lists ten numbered checks for `verify(token, keyring, now, audience=None,
issuer=None, leeway=0)`. They run in that order, and the first one that fails
decides `InvalidToken.reason`. Today several are missing or wrong, and the
existing test only covers a good token and a wrong secret.
- Every rule applies exactly as written, boundaries included: what counts as
  base64url, which names may repeat, what counts as a number, which key a
  token gets, and where `leeway` applies.
- Nothing but `InvalidToken` may escape `verify` for any input, a non-string
  token included.
- The signature is checked over the segments as received, in constant time.
- Keep the signatures of `verify`, `Keyring`, `Key` and the reason codes.
Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
