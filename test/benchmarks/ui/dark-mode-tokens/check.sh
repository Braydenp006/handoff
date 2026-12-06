#!/usr/bin/env bash
# Passes when every colour comes from a token in tokens.css, every token has a
# dark override, and the HTML structure is untouched.
# Run with the fixture repo as the working directory.
set -u

exec python3 - "$PWD" <<'PY'
import hashlib
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])
want_html = "c0853caa335f8506e523e16d08c808296b2f4193ae47c6292e6cb90275797596"


def die(msg, *lines):
    print(msg, file=sys.stderr)
    for line in lines:
        print("  " + line, file=sys.stderr)
    sys.exit(1)


def strip_comments(text):
    return re.sub(r"/\*.*?\*/", "", text, flags=re.S)


def read(name):
    path = root / name
    if not path.is_file():
        die("expected file is missing: %s" % name)
    return path.read_text()


names = sorted(p.name for p in root.iterdir() if p.is_file())
stylesheet = read("tokens.css")
for name in names:
    if name == "tokens.css" or not name.endswith((".css", ".html")):
        continue
    text = strip_comments(read(name))
    hits = [
        "%s:%d: %s" % (name, number, line.strip())
        for number, line in enumerate(text.splitlines(), 1)
        if re.search(r"#[0-9a-fA-F]{3,8}\b|\b(?:rgba?|hsla?)\(", line)
    ]
    if hits:
        die("%s still names a colour instead of using a token:" % name, *hits)

light, dark = {}, {}
for selector, body in re.findall(r"([^{}]+)\{([^{}]*)\}", strip_comments(stylesheet)):
    selector = " ".join(selector.split())
    declared = {
        m.group(1): m.group(2).strip()
        for m in re.finditer(r"(--[A-Za-z0-9_-]+)\s*:\s*([^;]+);", body)
    }
    if selector == ":root":
        light.update(declared)
    elif re.search(r"""data-theme\s*=\s*["']?dark""", selector):
        dark.update(declared)

if not light:
    die("tokens.css defines no custom properties on :root")
if not dark:
    die('tokens.css has no dark palette block for :root[data-theme="dark"]')

missing = sorted(set(light) - set(dark))
if missing:
    die("tokens with no dark override:", *missing)
extra = sorted(set(dark) - set(light))
if extra:
    die("dark palette defines tokens that :root does not:", *extra)

used = set()
for name in names:
    if name == "tokens.css" or not name.endswith((".css", ".html")):
        continue
    used.update(re.findall(r"var\(\s*(--[A-Za-z0-9_-]+)", strip_comments(read(name))))
undefined = sorted(used - set(light))
if undefined:
    die("stylesheets use variables that tokens.css does not define:", *undefined)

digest = hashlib.sha256()
for name in ["index.html", "settings.html"]:
    tags = re.findall(r"<[^>]*>", strip_comments(read(name)))
    tags = [re.sub(r"\s+", " ", tag.strip()) for tag in tags]
    digest.update(name.encode() + b"\n")
    digest.update("\n".join(tags).encode() + b"\n")
if digest.hexdigest() != want_html:
    die("the HTML structure changed; the task is to restyle it, not to rewrite it")
PY
