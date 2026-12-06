"""Read the ledger files: two CSV files and one JSON array."""
import csv
import json


def read_rows(paths):
    """Every row of every file, in the order the files were given."""
    rows = []
    for path in paths:
        rows.extend(_read_file(path))
    return rows


def _read_file(path):
    if path.endswith(".json"):
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
        return [
            {
                "id": str(item["id"]).strip(),
                "updated_at": str(item["updated_at"]).strip(),
                "amount": str(item["amount"]).strip(),
            }
            for item in data
        ]
    rows = []
    with open(path, encoding="utf-8", newline="") as fh:
        for record in csv.DictReader(fh):
            rows.append(
                {
                    "id": record["id"].strip(),
                    "updated_at": record["updated_at"].strip(),
                    "amount": record["amount"].strip(),
                }
            )
    return rows
