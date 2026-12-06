# Task: make the URL fetch helper's allowlist hold up

Category: security

Scope: allowlist.py, netcheck.py, fetch.py

Read only: allowlist.py, netcheck.py, fetch.py, README.md, tests/test_fetch.py

Where to look: `host_of`, `host_permitted`, `allowed_hosts` and `is_allowed` in allowlist.py, `is_internal_host` in netcheck.py, and `fetch` with its redirect loop in fetch.py.

Do not touch: README.md, tests/test_fetch.py.

`fetch.py` is the dashboard's only way out to the network: it may reach our own API hosts and nothing else. Today a request for something that merely looks allowlisted gets through, in several spellings. The behaviour required:

1. A URL is allowed only when its host is one of `ALLOWED_HOSTS`. The host is the part after `//` and before any `/`, `?` or `#`, minus any userinfo and the `@` that ends it (`https://api.example.com@evil.test/` points at `evil.test`), minus any port (`api.example.com:8443` is `api.example.com`), and with the brackets of an IPv6 literal stripped. The comparison is case-insensitive and one trailing dot on the host is ignored, so `https://API.Example.com./v1` is the same host as `https://api.example.com/v1`. Only `http` and `https` URLs that have a host are eligible at all; everything else is refused. A name that merely contains or starts with an allowlisted one (`api.example.com.evil.test`) is not allowlisted. `is_allowed` answers for any input it is handed, without raising.
2. Private, loopback, link-local and unspecified addresses are refused even if a list would accept them: `netcheck.is_internal_host(host)` must be true for `127.0.0.1`, `127.1.2.3`, `10.x`, `172.16`–`172.31`, `192.168.x`, `169.254.x`, `localhost`, `::1`, `fe80::/10`, `0.0.0.0` and `::`, and for the same IPv4 addresses written as one decimal number (`2130706433`) or in hexadecimal (`0x7f000001`); it must be false for ordinary names and public addresses, and it must not raise.
3. `fetch(url, opener=None)` applies that same rule to the start URL and to every redirect it follows. A hop whose target is not allowed raises `PermissionError` before that hop is opened, however the hop is spelled (absolute or relative `Location`, any 3xx status). At most `MAX_REDIRECTS` redirects are followed; more than that, or a redirect without a `Location`, raises `FetchError`. An allowed redirect still has to work, and the response at the end of the chain is what `fetch` returns.

Keep the module layout and the names `is_allowed`, `fetch`, `host_of`, `host_permitted`, `allowed_hosts`, `is_internal_host`, `Response`, `FetchError`, `default_opener`, `MAX_REDIRECTS` as they are. The tests use a fake opener, so nothing may require a real network.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
