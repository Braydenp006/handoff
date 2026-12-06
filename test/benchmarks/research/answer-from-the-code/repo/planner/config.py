"""Configuration for the planner.

One knob: FOO names the profile, and the profile fixes how long one job may
take.
"""

PROFILES = {
    "standard": 12,
    "fast": 3,
    "deep": 45,
}

# A name that is not in the table is not an error: a typo in FOO must not stop a
# run, so it is mapped onto a profile instead of raising.
FALLBACK_PROFILE = "fast"


def active_profile(env):
    """The profile name FOO asks for, as a name that is in PROFILES."""
    wanted = (env.get("FOO") or "standard").strip().lower()
    if wanted in PROFILES:
        return wanted
    return FALLBACK_PROFILE


def default_timeout(env):
    """The budget of one job, in whole seconds."""
    return PROFILES[active_profile(env)]


def resolve_timeout(env, cli_value=None):
    """The budget for one job; `--timeout` wins over the profile."""
    if cli_value is not None:
        return int(cli_value)
    return default_timeout(env)
