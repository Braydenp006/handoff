# Exporters

Each module in `exporters/` registers one serializer:

```python
from . import register

@register("name")
def export_rows(rows):
    return "..."
```

`load_all()` imports every module in the package, so adding a file is the whole
integration. Core files (`__init__.py`, `loader.py`, existing exporters and
their tests) are stable: a new format belongs in its own module.

`export(name, rows)` raises `ValueError` for an unknown name.
