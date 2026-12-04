# Task: paginate and retry the inventory API client

Category: api

Scope: client.py

Read only: client.py

Do not touch: anything else.

`client.fetch_all(base_url, token)` currently makes one unauthenticated request
and returns only the first page. The inventory API is:

- `GET /items?page=1` with `Authorization: Bearer <token>`;
- responses are `{"items": [...], "next": <page number or null>}`;
- pages continue until `next` is null.

Implement `fetch_all` so it:

- sends the bearer token on every request and follows `next` until null;
- returns the concatenated `items` in page order;
- retries 429 and 5xx responses, and network errors, up to **4 attempts total
  per page**, sleeping 0.05s, 0.1s then 0.2s between attempts; honour a numeric
  `Retry-After` header instead, but never sleep longer than 0.4s;
- uses a 2-second request timeout;
- raises `ApiError(status, body)` for a non-retryable 4xx and after the last
  failed attempt; `body` is the decoded response text;
- raises `ApiError(status, body)` when a successful response is not valid JSON;
- leaves `ApiError` and the function signature in place.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
