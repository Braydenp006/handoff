# Configuration loading

Settings are layered in this order, later wins:

1. command line
2. environment
3. configuration file
4. defaults

Values are converted to the type of their default, so a port is an int and
debug is a bool. `demo.py` shows the result for the local development setup.

The `cache_ttl` setting is special: a value of `0` disables caching.
