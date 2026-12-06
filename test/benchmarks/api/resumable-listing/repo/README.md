# listing

A small client for the listing API. `store.py` holds the items, `server.py`
runs the same API in-process against a store, so the tests need no network.

`client.list_all(base_url, limit=2)` walks the API and returns every item,
newest first.

## Wire format

    GET /items?limit=<n>&after=<cursor>
    GET /items?limit=<n>&offset=<k>

Both answer `200` with

    {"items": [{"id": "a"}, ...], "next": <cursor, next offset, or null>}

and `next` is null on the last page.

* `after` is the stable cursor: the page holds the items older than the named
  item. The first page leaves `after` out (the request carries no `offset`
  either), and the `next` it returns is the cursor of the last item it sent.
* `offset` names a positional window instead: the page holds the items at positions
  `k .. k+limit-1` of the list as it is at that moment. The `next` it returns
  is the next offset.
* A server under load answers `429` with a `Retry-After` header, and expects
  the same request to be sent again.
* Unknown cursor: `409`. `after` and `offset` together: `400`.

## Running the tests

    python3 tests/test_client.py
