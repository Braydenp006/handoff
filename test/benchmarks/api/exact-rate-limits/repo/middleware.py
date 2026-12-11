"""Rate limiting for one HTTP request. The rules are in README.md."""

import math


def client_address(request, trusted_proxies):
    forwarded = request.headers.get("X-Forwarded-For")
    if forwarded:
        return forwarded.split(",")[0].strip()
    return request.remote_addr


def request_key(request, trusted_proxies):
    api_key = request.headers.get("X-Api-Key")
    if api_key:
        return "key:" + api_key
    return "ip:" + client_address(request, trusted_proxies)


def handle(request, limiter, trusted_proxies=()):
    cost = int(request.headers.get("X-Cost", 1))
    decision = limiter.acquire(request_key(request, trusted_proxies), cost)
    headers = {"X-RateLimit-Remaining": str(decision.remaining)}
    if decision.allowed:
        return 200, headers
    headers["Retry-After"] = str(math.ceil(decision.retry_after))
    return 429, headers
