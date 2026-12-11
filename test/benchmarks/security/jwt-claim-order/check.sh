#!/usr/bin/env bash
# Passes when verifier.verify follows every rule in README.md, in order, on
# hand-built tokens: strict base64url, duplicate names, bool times, kid lookup,
# retired keys, the leeway boundaries and the reason each failure reports.
# Run with the fixture repo as the working directory.
set -u
set +e
output="$(timeout 30 python3 - <<'PY' 2>&1
import base64
import hashlib
import hmac
import secrets
import sys

calls = []
_real = hmac.compare_digest


def _spy(a, b):
    calls.append(1)
    return _real(a, b)


hmac.compare_digest = _spy
secrets.compare_digest = _spy

sys.path.insert(0, ".")
from errors import InvalidToken  # noqa: E402
from keys import Key, Keyring  # noqa: E402
import verifier  # noqa: E402

problems = []
K1, K2, K3 = b"first-secret", b"second-secret", b"old-secret"


def enc(data):
    if isinstance(data, str):
        data = data.encode("utf-8")
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def raw_token(header_json, payload_json, secret=K1, sig=None):
    head, body = enc(header_json), enc(payload_json)
    if sig is None:
        sig = enc(hmac.new(secret, (head + "." + body).encode(), hashlib.sha256).digest())
    return head + "." + body + "." + sig


def ring():
    return Keyring([Key("k1", K1), Key("k2", K2), Key("old", K3, retired_at=500)],
                   default="k1")


H = '{"alg":"HS256","kid":"k1"}'


def case(label, token, want, now=1000, keyring=None, **kw):
    try:
        got = verifier.verify(token, keyring or ring(), now, **kw)
    except InvalidToken as exc:
        if want != exc.reason:
            problems.append("%s: raised %r, want %r" % (label, exc.reason, want))
        return
    except Exception as exc:  # anything but InvalidToken is a bug
        problems.append("%s: raised %s: %s" % (label, type(exc).__name__, exc))
        return
    if isinstance(want, dict):
        if got != want:
            problems.append("%s: returned %r, want %r" % (label, got, want))
    else:
        problems.append("%s: accepted the token, want %r" % (label, want))


good = raw_token(H, '{"sub":"ann","exp":2000}')
case("a good token", good, {"sub": "ann", "exp": 2000})
case("no kid uses the default key", raw_token('{"alg":"HS256"}', '{"exp":2000}'), {"exp": 2000})
case("kid k2", raw_token('{"alg":"HS256","kid":"k2"}', '{"exp":2000}', K2), {"exp": 2000})
case("header JSON with spaces is signed as received",
     raw_token('{ "alg" : "HS256",  "kid":"k1" }', '{"exp":2000}'), {"exp": 2000})
case("exp as a float", raw_token(H, '{"exp":2000.5}'), {"exp": 2000.5})

# 1. structure and base64url
case("two segments", ".".join(good.split(".")[:2]), "malformed")
case("four segments", good + ".x", "malformed")
case("alg none with an empty signature", raw_token('{"alg":"none"}', '{"exp":2000}', sig=""), "malformed")
case("padding in a segment", enc(H) + "=." + good.split(".", 1)[1], "malformed")
h, b, s = good.split(".")
case("a + in the signature", h + "." + b + "." + s[:-1] + "+", "malformed")
case("a stray character the decoder would skip", h + "." + b + ".!" + s, "malformed")
case("a segment of length 4n+1", h + "." + b + "." + s + "A" * ((1 - len(s)) % 4 or 4), "malformed")
case("header is a JSON array", raw_token('["alg","HS256"]', '{"exp":2000}'), "malformed")
case("header is not UTF-8", raw_token(b'{"alg":"HS256","x":"\xff"}', '{"exp":2000}'), "malformed")
case("header names alg twice", raw_token('{"alg":"none","alg":"HS256"}', '{"exp":2000}'), "malformed")
case("not a string", good.encode(), "malformed")

# 2. alg
case("alg none with a signature", raw_token('{"alg":"none"}', '{"exp":2000}'), "bad_alg")
case("alg in lower case", raw_token('{"alg":"hs256"}', '{"exp":2000}'), "bad_alg")
case("alg HS512", raw_token('{"alg":"HS512"}', '{"exp":2000}'), "bad_alg")
case("alg missing", raw_token('{"kid":"k1"}', '{"exp":2000}'), "bad_alg")
case("alg as a list", raw_token('{"alg":["HS256"]}', '{"exp":2000}'), "bad_alg")
case("bad alg before unknown key", raw_token('{"alg":"RS256","kid":"zz"}', '{"exp":2000}'), "bad_alg")

# 3. key lookup
case("unknown kid does not fall back", raw_token('{"alg":"HS256","kid":"zz"}', '{"exp":2000}'), "unknown_key")
case("kid that is a number", raw_token('{"alg":"HS256","kid":1}', '{"exp":2000}'), "unknown_key")
case("no kid and no default", raw_token('{"alg":"HS256"}', '{"exp":2000}'),
     "unknown_key", keyring=Keyring([Key("k1", K1)]))
case("unknown key before a bad signature", raw_token('{"alg":"HS256","kid":"zz"}', '{"exp":2000}', sig=s), "unknown_key")

# 4. signature
case("signed with k2's secret but kid k1", raw_token(H, '{"exp":2000}', K2), "bad_signature")
case("bad signature before a broken payload", raw_token(H, 'not json', sig=s), "bad_signature")

# 5. payload
case("payload is not JSON", raw_token(H, "not json"), "malformed")
case("payload is a list", raw_token(H, "[1, 2]"), "malformed")
case("payload is not UTF-8", raw_token(H, b'{"exp":2000,"n":"\xfe"}'), "malformed")
case("payload names exp twice", raw_token(H, '{"exp":1,"exp":2000}'), "malformed")
case("nested object names a key twice", raw_token(H, '{"exp":2000,"x":{"a":1,"a":2}}'), "malformed")
case("exp missing", raw_token(H, '{"sub":"ann"}'), "malformed")
case("exp as a string", raw_token(H, '{"exp":"2000"}'), "malformed")
case("exp as a bool", raw_token(H, '{"exp":true}'), "malformed")
case("iat as a bool", raw_token(H, '{"exp":2000,"iat":false}'), "malformed")
case("nbf as null", raw_token(H, '{"exp":2000,"nbf":null}'), "malformed")

# 6. retired keys
OLD = '{"alg":"HS256","kid":"old"}'
case("retired key, issued before retirement", raw_token(OLD, '{"exp":2000,"iat":499}', K3), {"exp": 2000, "iat": 499})
case("retired key, issued at retirement", raw_token(OLD, '{"exp":2000,"iat":500}', K3), "retired_key")
case("retired key, no iat", raw_token(OLD, '{"exp":2000}', K3), "retired_key")
case("retired key before expired", raw_token(OLD, '{"exp":10,"iat":600}', K3), "retired_key")

# 7. and 8. times and leeway
case("now equals exp", raw_token(H, '{"exp":1000}'), "expired")
case("one second before exp", raw_token(H, '{"exp":1001}'), {"exp": 1001})
case("leeway keeps it alive", raw_token(H, '{"exp":991}'), {"exp": 991}, leeway=10)
case("leeway runs out", raw_token(H, '{"exp":990}'), "expired", leeway=10)
case("now equals nbf", raw_token(H, '{"exp":2000,"nbf":1000}'), {"exp": 2000, "nbf": 1000})
case("before nbf", raw_token(H, '{"exp":2000,"nbf":1001}'), "not_yet_valid")
case("leeway on nbf", raw_token(H, '{"exp":2000,"nbf":1005}'), {"exp": 2000, "nbf": 1005}, leeway=5)
case("leeway on nbf runs out", raw_token(H, '{"exp":2000,"nbf":1006}'), "not_yet_valid", leeway=5)
case("iat in the future", raw_token(H, '{"exp":2000,"iat":1001}'), "not_yet_valid")
case("iat now", raw_token(H, '{"exp":2000,"iat":1000}'), {"exp": 2000, "iat": 1000})
case("leeway on iat", raw_token(H, '{"exp":2000,"iat":1003}'), {"exp": 2000, "iat": 1003}, leeway=3)
case("expired before not yet valid", raw_token(H, '{"exp":900,"nbf":1500}'), "expired")

# 9. and 10. parties
P = '{"exp":2000,"iss":"auth","aud":"api"}'
case("issuer and audience match", raw_token(H, P), {"exp": 2000, "iss": "auth", "aud": "api"},
     issuer="auth", audience="api")
case("wrong issuer", raw_token(H, P), "bad_issuer", issuer="other")
case("missing iss", raw_token(H, '{"exp":2000}'), "bad_issuer", issuer="auth")
case("no issuer asked for", raw_token(H, P), {"exp": 2000, "iss": "auth", "aud": "api"})
case("issuer before audience", raw_token(H, P), "bad_issuer", issuer="x", audience="x")
case("aud list contains it", raw_token(H, '{"exp":2000,"aud":["web","api"]}'),
     {"exp": 2000, "aud": ["web", "api"]}, audience="api")
case("aud list without it", raw_token(H, '{"exp":2000,"aud":["web"]}'), "bad_audience", audience="api")
case("aud is a longer string", raw_token(H, '{"exp":2000,"aud":"api2"}'), "bad_audience", audience="api")
case("aud string inside a string", raw_token(H, '{"exp":2000,"aud":"web api"}'), "bad_audience", audience="api")
case("missing aud", raw_token(H, '{"exp":2000}'), "bad_audience", audience="api")

calls.clear()
case("constant time compare", good, {"sub": "ann", "exp": 2000})
if not calls:
    problems.append("the signature was not compared with hmac.compare_digest")

if problems:
    print("\n".join(problems), file=sys.stderr)
    sys.exit(1)
PY
)"
rc=$?
if [[ $rc -eq 124 ]]; then echo "the check did not finish within 30 seconds" >&2; exit 1; fi
if [[ $rc -ne 0 ]]; then printf '%s\n' "$output" >&2; exit 1; fi
