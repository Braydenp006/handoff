"""The listing client against a quiet server.

    python3 tests/test_client.py
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import client
import server
from store import ItemStore


def main():
    store = ItemStore([{"id": letter} for letter in "abcde"])
    api = server.start(store)
    try:
        got = client.list_all(api.base_url)
        want = [{"id": letter} for letter in "abcde"]
        assert got == want, got
        assert api.requests == 3, api.requests
    finally:
        api.stop()
    print("ok")


if __name__ == "__main__":
    main()
