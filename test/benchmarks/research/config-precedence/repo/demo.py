import os

from config import load

result = load(
    "settings.ini",
    env=os.environ,
    cli={"port": 0, "workers": 8, "db_url": ""},
)
for key in sorted(result):
    print("%s=%r" % (key, result[key]))
