# Task: verify Stripe-style webhook signatures

Category: api

Scope: webhook.py

Read only: webhook.py

Do not touch: anything else.

`webhook.verify(payload, header, secret, now)` currently signs only the payload, so a captured
request can be replayed forever, and it cannot handle more than one signature.

Implement the delivery scheme:

- the header is `t=<unix>,v1=<hex>[,v1=<hex>...]`, fields may appear in any
  order and may have spaces around the commas;
- the signed message is the timestamp string, a dot, then the raw payload:
  `b"<t>." + payload`;
- the HMAC is SHA-256 with `secret` as the key, compared with
  `hmac.compare_digest`;
- accept when **any** `v1` value matches; ignore unknown fields;
- reject when `t` or `v1` is missing, `t` is not an integer, a field is
  malformed, or `abs(now - t) > 300` (exactly 300 is still valid);
- never raise on malformed input: return `False` instead.

Keep the `verify` signature and return a bool. `payload` is bytes, `secret` is str and `now` is
an int.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
