"""Packs worker.py and what it needs into repo/worker.pyz, always the same bytes."""
import os
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
INSIDE = {"__main__.py": "worker.py", **{p: p for p in ("repo/auth.py", *("reference/%s.py" % n for n in ("api", "orders", "report", "store")))}}

if __name__ == "__main__":
    with zipfile.ZipFile(os.path.join(HERE, "repo", "worker.pyz"), "w") as packed:
        for name, path in INSIDE.items():
            with open(os.path.join(HERE, path), "rb") as f:
                packed.writestr(zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0)), f.read(), zipfile.ZIP_DEFLATED)
