"""JSON exporter."""

import json

from . import register


@register("json")
def export_json(rows):
    return json.dumps(rows, sort_keys=True, separators=(",", ":"))
