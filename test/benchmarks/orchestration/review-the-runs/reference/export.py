"""Lists for the office."""

import csv
import io


def to_text(loans):
    return "\n".join("%s has %s until %s" % (l["member"], l["book"], l["due"]) for l in loans)


def to_csv(loans):
    out = io.StringIO()
    rows = csv.writer(out, lineterminator="\n")
    rows.writerow(["member", "book", "due"])
    rows.writerows([l["member"], l["book"], l["due"]] for l in loans)
    return out.getvalue()
