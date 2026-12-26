"""Lists for the office."""


def to_text(loans):
    return "\n".join("%s has %s until %s" % (l["member"], l["book"], l["due"]) for l in loans)
