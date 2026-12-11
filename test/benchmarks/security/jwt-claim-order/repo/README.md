# tokens

`verifier.verify(token, keyring, now, audience=None, issuer=None, leeway=0)` checks
an HS256 token and returns its claims as a dict. Any problem raises
`errors.InvalidToken`, whose `.reason` is one of the codes below. The checks run
in this order and the first one that fails decides the reason.

1. `malformed`: the token is not exactly three segments joined by two dots;
   a segment is empty or is not unpadded base64url (only `A-Z a-z 0-9 - _`, no
   `=`, and a length that is not 1 more than a multiple of 4); or the header is
   not a JSON object encoded as UTF-8.
2. `bad_alg`: the header's `alg` is not exactly the string `"HS256"`.
3. `unknown_key`: with a `kid` header, the keyring has no key of that id. With
   no `kid`, the keyring has no default key.
4. `bad_signature`: the signature is not HMAC-SHA256, with the key's secret,
   of the first two segments exactly as received (`header.payload`). Compare in
   constant time.
5. `malformed`: the payload is not a JSON object encoded as UTF-8. In the header
   and the payload, a name that appears twice in one object is malformed. `exp`,
   `nbf` and `iat`, when present, must be numbers (int or float, never a
   bool), otherwise malformed. `exp` is required.
6. `retired_key`: the key has a `retired_at` time and the token has no `iat`, or
   its `iat` is at or after `retired_at`. Tokens issued before retirement stay
   valid.
7. `expired`: `now >= exp + leeway`.
8. `not_yet_valid`: `now < nbf - leeway`, or `iat > now + leeway`.
9. `bad_issuer`: `issuer` was given and the `iss` claim is not exactly equal.
10. `bad_audience`: `audience` was given and the `aud` claim is neither that
    string nor a list that contains it (a missing `aud` fails too).

Times are seconds since the epoch. `keys.Keyring(keys, default=None)` takes
`keys.Key(kid, secret, retired_at=None)` objects; `secret` is bytes.
