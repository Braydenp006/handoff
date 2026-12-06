"""Print the quarterly conversion table from values.json."""

import json

KEYS = ["q1", "q2", "q3", "q4"]


def load():
    with open("values.json", encoding="utf-8") as handle:
        return json.load(handle)


def main():
    values = load()
    missing = [key for key in KEYS if not isinstance(values.get(key), (int, float))]
    if missing:
        raise SystemExit("values.json has no number for: " + ", ".join(missing))

    print("quarter  score")
    for key in KEYS:
        print("%-7s  %5.1f" % (key.upper(), values[key]))
    print("total      %5.1f" % sum(values[key] for key in KEYS))


if __name__ == "__main__":
    main()
