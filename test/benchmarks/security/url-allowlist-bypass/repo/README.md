# urlsafe-fetch

The dashboard's only way out to the network.

- `allowlist.py` — the hosts we may call, and how a URL's host is read.
- `netcheck.py` — recognises addresses that must never be contacted.
- `fetch.py` — `is_allowed(url)` and `fetch(url, opener=None)`.

The opener is injectable, so the tests never touch the network:

```python
from fetch import Response, fetch

response = fetch("https://api.example.com/v1/status",
                 opener=lambda url: Response(200, {}, b"{}"))
assert response.status == 200
```

Redirects are the helper's own job: `fetch` asks the opener once per hop, so a
response with a 3xx status and a `Location` header is followed here rather than
by `urlopen`.
