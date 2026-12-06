"""Greeting templates, one per supported locale."""

CATALOGS = {
    "en": {"greeting": "Hello, {name}!"},
    "pt": {"greeting": "Olá, {name}!"},
    "fr": {"greeting": "Bonjour, {name} !"},
    "de": {"greeting": "Hallo, {name}!"},
}


def locales():
    return sorted(CATALOGS)
