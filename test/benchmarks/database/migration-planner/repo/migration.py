"""Migrations and the manifest that lists them."""


class Migration:
    def __init__(self, id, depends_on=(), irreversible=False):
        self.id = id
        self.depends_on = tuple(depends_on)
        self.irreversible = irreversible

    def __repr__(self):
        return "Migration(%r, %r, %r)" % (self.id, self.depends_on, self.irreversible)


def load(text):
    migrations = []
    for line in text.splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        mid, rest = line.split(":")
        irreversible = "!irreversible" in rest
        rest = rest.replace("!irreversible", "")
        deps = [d.strip() for d in rest.split(",") if d.strip()]
        migrations.append(Migration(mid.strip(), deps, irreversible))
    return migrations
