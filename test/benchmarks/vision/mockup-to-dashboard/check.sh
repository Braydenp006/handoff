#!/usr/bin/env bash
# Passes when the page structure, copy and palette match mockup.png.
# Run with the fixture repo as the working directory.
set -u

if [[ ! -f index.html || ! -f styles.css ]]; then
  echo "index.html and styles.css are both required" >&2
  exit 1
fi

if ! python3 - <<'PY'
import re
import sys
from html.parser import HTMLParser

problems = []

def fail(message):
    problems.append(message)

class Page(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.texts = []
        self.articles = 0
        self.labels = 0
        self.values = 0
        self.images = 0
        self.scripts = 0
        self.links = []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        classes = set((attrs.get("class") or "").split())
        if tag == "article" and "stat" in classes:
            self.articles += 1
        if tag == "p" and "stat-label" in classes:
            self.labels += 1
        if tag == "p" and "stat-value" in classes:
            self.values += 1
        if tag == "img":
            self.images += 1
        if tag == "script":
            self.scripts += 1
        if tag == "link":
            self.links.append(attrs.get("href") or "")

    def handle_data(self, data):
        text = " ".join(data.split())
        if text:
            self.texts.append(text)

page = Page()
page.feed(open("index.html", encoding="utf-8").read())
page.close()

expected_text = [
    "Acme Analytics",
    "Overview",
    "Reports",
    "Settings",
    "Monthly performance",
    "Revenue",
    "$48,120",
    "Active users",
    "2,340",
    "Churn",
    "1.8%",
    "Export CSV",
    "Last updated 5 minutes ago",
]
position = 0
for wanted in expected_text:
    try:
        position = page.texts.index(wanted, position) + 1
    except ValueError:
        fail("page text is missing %r in the expected order" % wanted)

if page.articles != 3:
    fail("expected exactly 3 article.stat cards, got %d" % page.articles)
if page.labels != 3:
    fail("expected exactly 3 p.stat-label elements, got %d" % page.labels)
if page.values != 3:
    fail("expected exactly 3 p.stat-value elements, got %d" % page.values)
if page.images:
    fail("the page must not embed images")
if page.scripts:
    fail("the page must not add scripts")
if not any(link.endswith("styles.css") for link in page.links):
    fail("index.html does not link styles.css")

css = open("styles.css", encoding="utf-8").read()
html = open("index.html", encoding="utf-8").read()
if "mockup.png" in css or "mockup.png" in html:
    fail("do not reference mockup.png from the page")

clean_css = re.sub(r"/\*.*?\*/", "", css, flags=re.S).lower()
for colour, where in (
    ("#f5f5f0", "page background"),
    ("#1b2a41", "top bar"),
    ("#ffffff", "card surface"),
    ("#d8d8d0", "borders"),
    ("#6b6b76", "muted text"),
    ("#1b1b1f", "body text"),
    ("#2f6f4e", "export button"),
):
    if colour not in clean_css:
        fail("styles.css is missing the %s colour %s" % (where, colour))

stats_block = re.search(r"\.stats\s*\{([^}]*)\}", css, flags=re.S)
if stats_block is None:
    fail("styles.css has no .stats rule")
elif not re.search(r"display\s*:\s*(grid|flex)", stats_block.group(1), flags=re.I):
    fail(".stats must use a grid or flex layout")

if problems:
    for problem in problems:
        print(problem, file=sys.stderr)
    sys.exit(1)
PY
then
  exit 1
fi

want_sha="b8b7f6448176ecf6b3a147137e962ed0d05cc03c7306a88dbdd22b6220f918de"
got_sha="$(sha256sum mockup.png | cut -d' ' -f1)"
if [[ "$got_sha" != "$want_sha" ]]; then
  echo "mockup.png was modified; build the page to match it" >&2
  exit 1
fi
